# Copyright 2026 Esri
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#    http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

defmodule ArcGIS.AsyncJob do
  @moduledoc """
  ArcGIS supports running various requests asynchronously.

  In these cases, the response to a request is a document with a status
  and a URL. While the job is not completed, the URL updates the status
  of the job. When it is completed, the URL returns the results (if any).

  Passing `async: true` to requests made through an `ArcGIS.Portal` will
  attempt to run the request asynchronously, and on success will return an
  `%ArcGIS.AsyncJob{}` struct.

  To check on a job's status, pass an `%ArcGIS.AsyncJob{}` struct to
  `ArcGIS.AyncJob.update/2`.
  """
  alias ArcGIS.Telemetry

  defstruct [:url, status: :pending]

  @type job_status ::
          :pending | :in_progress | :completed_successfully | :completed_with_errors | :unknown

  @type t :: %__MODULE__{
          status: job_status,
          url: String.t()
        }

  @doc """
  If the passed in parameter is an async job that is still running, returns true.
  """
  # TODO: rename to something that indicates it is still running
  @spec valid_response?(term()) :: boolean()
  def valid_response?(%{"statusUrl" => _}), do: true
  def valid_response?(%{"resultUrl" => _}), do: true
  def valid_response?(_), do: false

  @spec from_response(term()) :: t()
  @doc """
  Creates an `%ArcGIS.AsyncJob{}` from a raw response map
  """
  def from_response(response) when is_map(response) do
    url = Map.get(response, "resultUrl") || Map.get(response, "statusUrl")

    %__MODULE__{url: url}
    |> update_job_status(response)
  end

  @spec update(t(), options :: ArcGIS.Portal.portal_options()) ::
          {:ok, t()} | {:ok, t(), result :: map()} | {:error, reason :: String.t()}
  @doc """
  Attempts to fetch the update URL of the async job passed in,
  and returns a new `%ArcGIS.AsyncJob{}` struct.

  On job completion, any job result data will be returned as the
  third member of the returned tuple.
  """
  def update(%__MODULE__{} = job, options \\ []) do
    request = build_request(job.url, options)

    telemetry =
      options
      |> Keyword.get(:telemetry, %Telemetry{})
      |> Kernel.put_in([Access.key!(:metadata), :http_method], :get)
      |> Kernel.put_in([Access.key!(:metadata), :url], job.url)

    get_args = [
      request_timeout: Keyword.get(options, :timeout, ArcGIS.default_query_timeout())
    ]

    with {:ok, %{body: body}} = response <- Req.get(request, get_args),
         :noerror <- ArcGIS.check_for_error(response) do
      Telemetry.handle_success(telemetry)

      # update the job, either newly from the body itself if contains a URL,
      # otherwise update the job itself
      job =
        cond do
          valid_response?(body) -> from_response(body)
          Map.has_key?(body, "status") -> update_job_status(job, body)
          true -> %__MODULE__{job | status: :completed_successfully}
        end

      if is_done?(job) do
        {:ok, job, body}
      else
        {:ok, job}
      end
    else
      error -> Telemetry.handle_error(error, telemetry)
    end
  end

  @doc """
  Polls an async job until it completes, fails, or times out.

  `:timeout` bounds the entire wait in milliseconds (default:
  `ArcGIS.default_query_timeout/0`) and is also passed to `update/2` as the
  request timeout.

  `:interval` sets the delay between polls in milliseconds
  (default: 1000).

  All options are passed to `update/2`.

  A successful response with neither a status field nor a job URL causes
  `await/2` to return `:ok`; `update/2` returns that response as result data.
  """
  @spec await(t(), keyword()) :: {:ok, result :: map()} | {:error, term()}
  def await(%__MODULE__{} = job, options \\ []) do
    timeout = Keyword.get(options, :timeout, ArcGIS.default_query_timeout())
    interval = Keyword.get(options, :interval, 1000)

    task = Task.async(fn -> poll({:ok, job}, interval, options) end)

    case Task.yield(task, timeout) do
      {:ok, result} ->
        result

      {:exit, reason} ->
        {:error, reason}

      nil ->
        Task.shutdown(task, :brutal_kill)
        {:error, :timeout}
    end
  end

  defp update_job_status(%__MODULE__{} = job, %{"status" => status}) do
    %__MODULE__{job | status: parse_status(status)}
  end

  defp update_job_status(%__MODULE__{} = job, _), do: job

  defp poll({:ok, %{status: status}, _result}, _interval, _options)
       when status in [:completed_with_errors, :unknown] do
    {:error, :job_failed}
  end

  defp poll({:ok, _job, result}, _interval, _options) do
    {:ok, result}
  end

  defp poll({:ok, %{status: status} = job}, interval, options)
       when status in [:pending, :in_progress] do
    Process.sleep(interval)

    job
    |> update(options)
    |> poll(interval, options)
  end

  defp poll({:ok, _}, _interval, _options) do
    {:error, :job_failed}
  end

  defp poll({:error, _} = error, _interval, _options), do: error

  defp parse_status(status) when is_binary(status) do
    status |> String.downcase() |> to_status()
  end

  defp parse_status(_status), do: :unknown

  defp to_status("pending"), do: :pending

  defp to_status("executing"), do: :in_progress
  defp to_status("inprogress"), do: :in_progress
  defp to_status("partial"), do: :in_progress
  defp to_status("processing"), do: :in_progress

  defp to_status("completed"), do: :completed_successfully

  defp to_status("completedwitherrors"), do: :completed_with_errors
  defp to_status("failed"), do: :completed_with_errors
  defp to_status(_), do: :unknown

  defp is_done?(%__MODULE__{status: :in_progress}), do: false
  defp is_done?(%__MODULE__{status: :pending}), do: false
  defp is_done?(_), do: true

  defp build_request(url, options) do
    params =
      %{}
      |> Map.put(:clientId, ArcGIS.Portal.client_id(options))
      |> Map.put(:f, ArcGIS.Portal.response_format(options))
      |> Map.merge(Keyword.get(options, :params, %{}))

    headers =
      %{}
      |> ArcGIS.Portal.add_token_header(Keyword.get(options, :auth_token))
      |> Map.merge(Keyword.get(options, :headers, %{}))

    [url: url, params: params, headers: headers]
    |> Keyword.merge(Application.get_env(:arcgis, :req_defaults, []))
  end
end
