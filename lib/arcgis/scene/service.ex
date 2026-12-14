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

defmodule ArcGIS.Scene.Service do
  @moduledoc "Access to scene services, including publishing and cache management."

  alias ArcGIS.{AsyncJob, Portal}
  alias ArcGIS.Portal.Item
  alias ArcGIS.Portal.Item.{PublishParameters, PublishResult}

  @enforce_keys [:portal, :id, :owner, :url]
  defstruct [:portal, :id, :owner, :url]

  @type t :: %__MODULE__{
          portal: Portal.t(),
          id: String.t(),
          owner: String.t(),
          url: String.t()
        }

  @doc "Sends a GET request to a scene service."
  @spec get(t(), String.t() | nil, Portal.request_options()) :: {:ok, term()} | {:error, term()}
  def get(service, resource, options \\ [])

  def get(%__MODULE__{url: url} = service, resource, options)
      when is_binary(url) and (is_binary(resource) or is_nil(resource)) do
    case URI.new(url) do
      {:ok, %URI{scheme: scheme, host: host} = uri}
      when scheme in ["http", "https"] and is_binary(host) and host != "" ->
        uri = if is_nil(resource), do: uri, else: URI.append_path(uri, resource)
        Portal.get(service.portal, uri, options)

      _ ->
        {:error, {:invalid_scene_service_url, url}}
    end
  end

  def get(%__MODULE__{url: url}, resource, _options)
      when is_binary(resource) or is_nil(resource),
      do: {:error, {:invalid_scene_service_url, url}}

  @doc """
  Submits publication of a feature service as a scene service.

  `parameters` is the publish parameters map. Options include `:folder_id` and
  `:build_initial_cache`, as well as portal request options. Returns the scene
  and a job to pass to `ArcGIS.AsyncJob.await/2`; it does not wait for the job.

  If the response is malformed, the error is
  `{:invalid_scene_publish_response, response, item}`. `item` is a portal item
  suitable for rollback when the response contains an allocated item ID, or
  `nil` otherwise.
  """
  @spec publish(Portal.t(), Item.t(), map(), keyword()) ::
          {:ok, t(), AsyncJob.t()} | {:error, term()}
  def publish(portal, item, parameters, options \\ [])

  def publish(
        %Portal{} = portal,
        %Item{owner: owner} = item,
        parameters,
        options
      ) do
    {folder_id, options} = Keyword.pop(options, :folder_id)
    {build_initial_cache, request_options} = Keyword.pop_values(options, :build_initial_cache)

    form = %PublishParameters{
      file_type: "featureService",
      output_type: "sceneService",
      publish_parameters: parameters,
      folder_id: folder_id,
      build_initial_cache: List.first(build_initial_cache)
    }

    case Item.publish(portal, item, form, request_options) do
      {:ok, [%PublishResult{item_id: scene_id, url: url, job: job} | _]}
      when is_binary(url) and url != "" ->
        scene = %__MODULE__{portal: portal, id: scene_id, owner: owner, url: url}
        {:ok, scene, job}

      {:ok, [%PublishResult{response: response} | _]} ->
        invalid_publish_response(response, owner)

      {:error, {:invalid_publish_response, response}} ->
        invalid_publish_response(response, owner)

      {:error, _} = error ->
        error
    end
  end

  defp invalid_publish_response(
         %{"services" => [%{"serviceItemId" => scene_id} | _]} = response,
         owner
       )
       when is_binary(scene_id) and scene_id != "" do
    item = %Item{id: scene_id, owner: owner, type: "Scene Service"}
    {:error, {:invalid_scene_publish_response, response, item}}
  end

  defp invalid_publish_response(response, _owner),
    do: {:error, {:invalid_scene_publish_response, response, nil}}

  @doc """
  Submits a cache rebuild for the given layer IDs and returns an async job.
  """
  @spec rebuild_cache(t(), [non_neg_integer()], Portal.request_options()) ::
          {:ok, AsyncJob.t()} | {:error, term()}
  def rebuild_cache(%__MODULE__{} = scene, layers, options \\ []) when is_list(layers) do
    with true <- layers != [] and Enum.all?(layers, &(is_integer(&1) and &1 >= 0)),
         {:ok, admin_url} <- admin_url(scene.url) do
      url = URI.append_path(admin_url, "/rebuildCache")
      form = %{layers: Enum.join(layers, ",")}

      case Portal.post(scene.portal, url, form, options) do
        {:ok, %{"jobId" => job_id} = response}
        when is_binary(job_id) and job_id != "" and not is_map_key(response, "error") ->
          if Map.get(response, "success") == false do
            {:error, {:invalid_cache_rebuild_response, response}}
          else
            job_url = URI.append_path(admin_url, "/jobs/" <> encode_segment(job_id))
            {:ok, %AsyncJob{status: :pending, url: URI.to_string(job_url)}}
          end

        {:ok, response} ->
          {:error, {:invalid_cache_rebuild_response, response}}

        {:error, _} = error ->
          error
      end
    else
      false -> {:error, :invalid_layers}
      {:error, _} = error -> error
    end
  end

  defp admin_url(url) do
    case URI.new(url) do
      {:ok, %URI{scheme: scheme, host: host, path: path} = uri}
      when scheme in ["http", "https"] and is_binary(host) and host != "" and is_binary(path) ->
        case ArcGIS.Service.to_admin_uri(uri) do
          ^uri -> {:error, {:invalid_scene_service_url, url}}
          admin -> {:ok, admin}
        end

      _ ->
        {:error, {:invalid_scene_service_url, url}}
    end
  end

  defp encode_segment(segment), do: URI.encode(segment, &URI.char_unreserved?/1)
end
