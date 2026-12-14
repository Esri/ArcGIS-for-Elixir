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

defmodule ArcGIS.Portal do
  @moduledoc """
  An ArcGIS Portal. This may refer to an ArcGIS Online endpoint or an ArcGIS Enterprise installation.
  """
  require ArcGIS.Portal.Macros

  alias ArcGIS.Portal.Macros
  alias ArcGIS.Telemetry
  alias ArcGIS.Utils

  @enforce_keys [:base_url]
  defstruct [
    :base_url,
    help_url: :unknown,
    cdn_url: :unknown,
    helper_services: %{},
    name: :unknown,
    type: :unknown,
    properties: %{},
    version: :unknown,
    verify_tls: true
  ]

  @typedoc "A portal item ID"
  @type id :: String.t()

  @type portal_type :: :online | :enterprise | :other | :unknown
  @type portal_version :: {year :: number, release :: number} | :unknown

  @type hosted_service_definition :: %{
          url: URI.t(),
          parameters: %{String.t() => String.t()}
        }

  @type hosted_service_name :: String.t()

  @typedoc """
  The configuration of an ArcGIS portal necessary for its use, in particular the base_url
  """
  @type t :: %__MODULE__{
          base_url: URI.t(),
          cdn_url: URI.t() | :unknown,
          help_url: URI.t() | :unknown,
          helper_services: %{
            hosted_service_name =>
              ArcGIS.Portal.HelperService.t() | [ArcGIS.Portal.HelperService.t()]
          },
          name: String.t() | :unknown,
          properties: map(),
          type: portal_type,
          version: portal_version,
          verify_tls: boolean
        }

  @type url_meta :: %{String.t() => String.t()}
  @type portal_option ::
          {:auth_token, String.t()}
          | {:client_id, String.t()}
          | {:headers, url_meta}
          | {:params, url_meta}
          | {:portal, t()}
          | {:timeout, :infinity | pos_integer()}
          | {:async, boolean()}
          | {:verify_tls, boolean() | nil}
  @type portal_options :: [portal_option()]

  @type aggregate_type :: :avg | :count | :max | :min | :sum
  @type aggregate :: %{type: aggregate_type, field: String.t(), name: String.t()}
  @type response_format :: :geojson | :htmnl | :json | :pbf
  @type order_by_field :: :atom | String.t() | {:atom | String.t(), :asc | :desc}
  @type query_option ::
          {:is_features_query?, boolean()}
          | {:aggregates, [aggregate]}
          | {:fields, [String.t()]}
          | {:geometry?, boolean}
          | {:limit, non_neg_integer()}
          | {:offset, non_neg_integer()}
          | {:order_by, order_by_field() | [order_by_field]}
          | {:response_format, response_format}
          | {:where, String.t()}
  @type request_option :: portal_option | query_option | {:transform, transform_fn}
  @type request_options :: [request_option()]
  @type request_data :: [url: String.t(), params: url_meta, headers: url_meta]

  @typedoc "A function that transforms raw ArcGIS results into a more preferable form. Both one- and two-arity functions are supported, with the two arity receiving a map of metadata including such things as the spatial reference if available."
  @type transform_fn ::
          (source :: map -> transformed :: term)
          | (source :: map, metadata :: map -> transformed :: term)

  @type get_options :: request_option()
  @type post_options :: request_option()
  @type form_data :: map

  @arcgis_online_baseurl URI.new!("https://arcgis.com/")

  @spec new(url :: String.t()) :: {:ok, t()} | {:error, reason :: String.t()}
  @doc "Create a `t:Portal.t/0` from its base URL."
  def new(url) do
    {:ok, %__MODULE__{base_url: URI.new!(url)}}
  rescue
    _error -> {:error, "Bad portal #{inspect(url)}"}
  end

  @spec discover((portal_url :: String.t()) | t(), options :: portal_options) ::
          {:ok, t()} | {:error, reason :: String.t()}
  @doc """
  Discovers the version, type (`:online` or `:enterprise`), etc. of a portal and returns a new `%ArcGIS.Portal{}` with this information
  """
  def discover(portal, options \\ [])

  def discover(%__MODULE__{} = portal, options) do
    case self(portal, options) do
      {:ok, self} ->
        {
          :ok,
          %__MODULE__{
            portal
            | cdn_url: cdn_url_from_self(self),
              help_url: help_url_from_self(self),
              helper_services: helper_services_from_self(self),
              name: name_from_self(self),
              properties: properties_from_self(self),
              type: type_from_self(self),
              version: version_from_self(self)
          }
        }

      error ->
        error
    end
  end

  def discover(portal_url, options) when is_binary(portal_url) do
    case new(portal_url) do
      {:ok, portal} -> discover(portal, options)
      error -> error
    end
  end

  @spec self(t(), options :: portal_options) :: {:ok, map} | {:error, reason :: String.t()}
  @doc "Returns information about the Portal using the `self` query"
  def self(%__MODULE__{} = portal, options \\ []) do
    get(portal, "/portals/self", options)
  end

  @spec default_portal :: t()
  @doc """
  Returns the default portal. The portal (if any) defined in the
  application configuration will be used, with ArcGIS Online used as the ultimate fallback.
  """
  def default_portal do
    case Application.get_env(:arcgis, :portal) do
      %__MODULE__{} = portal -> portal
      _ -> %__MODULE__{base_url: @arcgis_online_baseurl, type: :online}
    end
  end

  @spec only_portal_options(Keyword.t()) :: [portal_option()]
  @doc false
  def only_portal_options(options) do
    known_options = [:auth_token, :client_id, :headers, :params, :portal]

    Keyword.filter(
      options,
      fn {key, _value} -> Enum.member?(known_options, key) end
    )
  end

  @spec get(t(), resource :: String.t() | URI.t(), [get_options]) ::
          {:ok, ArcGIS.Portal.ResultSet.t() | map() | term()} | {:error, reason :: String.t()}
  @doc """
  Performs an HTTP GET request, checking for errors.

  If the results are paged, then an `%ArcGIS.Portal.ResultSet{}` with the next offset and results is returned.

  Queries that result in a single, unpaged response are returned as a map.

  Passing in a transform function with the `transform` option allows processing the returned data into a
  preferred shape (e.g. a struct) when the query is successful. In the case of responses with multiple results,
  the transform function will be applied to each result.
  """
  def get(portal, resource, options \\ []) do
    {request, _form_data} = build_request(portal, resource, %{}, options)

    telemetry =
      options
      |> Keyword.get(:telemetry, %Telemetry{})
      |> Kernel.put_in([Access.key!(:metadata), :http_method], :get)
      |> Kernel.put_in([Access.key!(:metadata), :url], Keyword.get(request, :url))

    get_args = [
      connect_options: transport_options(portal, options),
      request_timeout: Keyword.get(options, :timeout, ArcGIS.default_query_timeout())
    ]

    with {:ok, %{body: body}} = response <- Req.get(request, get_args),
         :noerror <- ArcGIS.check_for_error(response) do
      Telemetry.handle_success(telemetry)
      {:ok, handle_response_body(body, options)}
    else
      error -> Telemetry.handle_error(error, telemetry)
    end
  end

  @spec post(t(), resource :: String.t() | URI.t(), form_data, [post_options]) ::
          {:ok, ArcGIS.Portal.ResultSet.t() | map() | term()} | {:error, reason :: String.t()}
  @doc """
  Performs an HTTP POST request, checking for errors.

  If the results are paged, then an `%ArcGIS.Portal.ResultSet{}` with the next offset and results is returned.

  Queries that result in a single, unpaged response are returned as a map.

  Passing in a transform function with the `transform` option allows processing the returned data into a
  preferred shape (e.g. a struct) when the query is successful. In the case of responses with multiple results,
  the transform function will be applied to each result.
  """
  def post(portal, resource, form_data, options \\ []) do
    {request, form_data} =
      build_request(portal, resource, form_data, options)

    telemetry =
      options
      |> Keyword.get(:telemetry, %Telemetry{})
      |> Kernel.put_in([Access.key!(:metadata), :http_method], :post)
      |> Kernel.put_in([Access.key!(:metadata), :url], Keyword.get(request, :url))

    post_args =
      [
        form: form_data,
        connect_options: transport_options(portal, options),
        receive_timeout: ArcGIS.default_query_timeout()
      ]

    with {:ok, %{body: body}} = response <- Req.post(request, post_args),
         :noerror <- ArcGIS.check_for_error(response) do
      Telemetry.handle_success(telemetry)
      {:ok, handle_response_body(body, options)}
    else
      error -> Telemetry.handle_error(error, telemetry)
    end
  end

  defp transport_options(portal, options) do
    app_transport_opts = Application.get_env(:arcgis, :tls_transport_opts, [])
    request_transport_opts = Keyword.get(options, :transport_opts, [])

    merged_transport_opts =
      Keyword.merge(app_transport_opts, request_transport_opts)

    no_tls =
      portal.verify_tls === false or
        Keyword.get(options, :verify_tls) === false

    base =
      if no_tls do
        [timeout: ArcGIS.default_query_timeout(), transport_opts: [verify: :verify_none]]
      else
        [timeout: ArcGIS.default_query_timeout(), transport_opts: []]
      end

    Keyword.update(base, :transport_opts, merged_transport_opts, fn existing ->
      Keyword.merge(existing, merged_transport_opts)
    end)
  end

  defp transform_results(results, options, metadata \\ %{}) do
    case Keyword.get(options, :transform) do
      nil ->
        results

      transform when is_function(transform, 1) ->
        if is_list(results) do
          Enum.map(results, transform)
        else
          transform.(results)
        end

      transform when is_function(transform, 2) ->
        if is_list(results) do
          Enum.map(results, fn result -> transform.(result, metadata) end)
        else
          transform.(results, metadata)
        end
    end
  end

  defp handle_response_body(
         %{"objectIdFieldName" => _, "features" => results} = page,
         options
       ) do
    offset = Keyword.get(options, :offset, 0)

    spatial_reference =
      page
      |> Map.get("spatialReference", %{})
      |> ArcGIS.SpatialReference.from_map()

    geometry_type =
      geometry_module_for(
        Map.get(page, "geometryType", ""),
        Map.get(page, "hasZ", false),
        Map.get(page, "hasM", false)
      )

    metadata = %{spatial_reference: spatial_reference, geometry_type: geometry_type}

    %ArcGIS.Portal.ResultSet{
      results: transform_results(results, options, metadata),
      next_offset: offset + Enum.count(results),
      offset: offset,
      more?: Map.get(page, "exceededTransferLimit", false),
      spatial_reference: spatial_reference
    }
  end

  defp handle_response_body(
         %{"results" => results, "nextStart" => offset, "start" => start} = page,
         options
       ) do
    %ArcGIS.Portal.ResultSet{
      results: transform_results(results, options),
      next_offset: offset,
      offset: start,
      more?: start + Enum.count(results) < page["total"]
    }
  end

  defp handle_response_body(body, options) do
    if ArcGIS.AsyncJob.valid_response?(body) do
      ArcGIS.AsyncJob.from_response(body)
    else
      transform_results(body, options)
    end
  end

  @spec geometry_module_for(esri_type :: String.t(), z? :: boolean, m? :: boolean) ::
          geometry_struct :: atom
  def geometry_module_for("", _z, _m), do: :unknown
  Macros.geometry_module_for("esriGeometryMultipoint", "Geometry.MultiPoint")
  Macros.geometry_module_for("esriGeometryPoint", "Geometry.Point")
  Macros.geometry_module_for("esriGeometryPolygon", "Geometry.Polygon")
  Macros.geometry_module_for("esriGeometryPolyline", "Geometry.MultiLineString")

  @spec build_request(
          portal :: t(),
          relative_path :: String.t() | URI.t(),
          form_data :: map(),
          request_options
        ) :: {request_data, form_data}
  # Returns the url, parameters, and headers for an HTTP request given a path to an endpoint relative to the
  # Portal's default URL and additional options such as authentication information.
  #
  # By default, results are requested in JSON format.
  defp build_request(%__MODULE__{} = portal, relative_path, form_data, options) do
    url = portal |> sharing_resource_url(relative_path) |> to_string()

    params =
      query_parameters(options, form_data, Keyword.get(options, :is_features_query?, false))
      |> add_async_param(options)
      |> Map.put(:clientId, client_id(options))
      |> Map.put(:f, response_format(options))
      |> Map.merge(Keyword.get(options, :params, %{}))

    form_data = resolve_field_puns(form_data)

    headers =
      %{}
      |> add_token_header(Keyword.get(options, :auth_token))
      |> Map.merge(Keyword.get(options, :headers, %{}))

    request =
      [url: url, params: params, headers: headers]
      |> Keyword.merge(Application.get_env(:arcgis, :req_defaults, []))

    {request, form_data}
  end

  defp resolve_field_puns(form_data) do
    if Enum.empty?(form_data) do
      form_data
    else
      field_puns = [
        {:geometry, :returnGeometry},
        {:limit, :resultRecordCount},
        {:offset, :resultOffset},
        {:fields, :outFields},
        {:aggregates, :outStatistics}
      ]

      Enum.reduce(field_puns, form_data, fn {name, pun}, form_data ->
        value = Map.get(form_data, name)

        if value != nil and Map.get(form_data, pun) == nil do
          form_data
          |> Map.put(pun, value)
          |> Map.delete(name)
        else
          form_data
        end
      end)
    end
  end

  @doc false
  def add_token_header(headers, nil), do: headers

  def add_token_header(headers, token) do
    Map.put(headers, "x-esri-authorization", "Bearer #{token}")
  end

  @doc false
  def client_id(options) do
    Keyword.get(options, :client_id, ArcGIS.client_id())
  end

  @doc false
  def response_format(options) do
    Keyword.get(options, :response_format, "json")
  end

  defp add_async_param(params, options) do
    case Keyword.get(options, :async) do
      true -> Map.put(params, :async, true)
      _ -> params
    end
  end

  @doc false
  @spec user_resource_path(String.t() | nil, [String.t() | nil]) :: String.t()
  def user_resource_path(owner, segments) do
    path =
      Enum.map_join([owner | segments], "/", fn part ->
        URI.encode(to_string(part), &URI.char_unreserved?/1)
      end)

    "/content/users/" <> path
  end

  @doc false
  @spec sharing_resource_url(t(), String.t() | URI.t()) :: URI.t()
  def sharing_resource_url(portal, resource) do
    resource |> URI.parse() |> create_sharing_api_url(portal)
  end

  defp create_sharing_api_url(
         %{scheme: nil, path: relative_path},
         %__MODULE__{base_url: base_url} = _portal
       ) do
    base_url
    |> URI.append_path("/sharing/rest")
    |> URI.append_path(relative_path)
  end

  defp create_sharing_api_url(url, _portal), do: url

  @spec query_parameters(
          options :: request_options(),
          form_data :: list | map,
          is_features_query? :: boolean
        ) :: map
  defp query_parameters(_options, _form_data, false), do: %{}

  defp query_parameters(options, form_data, true) do
    %{
      returnGeometry: param(options, :geometry?, form_data, :returnGeometry, false),
      resultRecordCount:
        param(options, :limit, form_data, :resultRecordCount, fn v -> Utils.to_integer(v, 10) end),
      resultOffset: param(options, :offset, form_data, :resultOffset, &Utils.to_integer/1)
    }
    |> add_param(options, :where, form_data, :where, &where/1)
    |> add_param(options, :fields, form_data, :outFields, &out_fields/1)
    |> add_param(options, :order_by, form_data, :orderByFields, &order_by_field/1)
    |> add_aggregates(param(options, :aggregates, form_data, :outStatistics, nil))
  end

  # This function takes the args map that will be pass into the request, along with the
  # caller-supplied options keywords and the field in the options to be consulted, the
  # caller-supplied form_data map and the field that is used in the form fieldsm
  # and finally a function or a literal value that processes values from the options
  # array (but only if the options are used). Values in the form_data override values
  # in the options.
  defp add_param(args, options, options_field, form_data, form_field, post_fn_or_default) do
    case param(options, options_field, form_data, form_field, post_fn_or_default) do
      nil -> args
      [] -> args
      "" -> args
      value -> Map.put(args, form_field, value)
    end
  end

  defp param(options, options_field, form_data, form_field, post_fn_or_default) do
    if Access.get(form_data, form_field) == nil do
      param_from_options(options, options_field, post_fn_or_default)
    else
      nil
    end
  end

  defp param_from_options(options, field, post_fn) when is_function(post_fn, 1) do
    post_fn.(Keyword.get(options, field))
  end

  defp param_from_options(options, field, default) do
    Keyword.get(options, field, default)
  end

  defp order_by_field(order_by) when not is_nil(order_by) and order_by != [] do
    order_by
    |> List.wrap()
    |> Enum.map_join(", ", &to_order_by_field/1)
  end

  defp order_by_field(_order_by), do: nil

  defp to_order_by_field({field_name, :asc}), do: "#{field_name} ASC"
  defp to_order_by_field({field_name, :desc}), do: "#{field_name} DESC"
  defp to_order_by_field(field_name), do: to_string(field_name)

  defp add_aggregates(args, nil), do: args

  defp add_aggregates(args, aggregates) do
    args
    |> Map.delete(:outFields)
    |> Map.delete(:resultRecordCount)
    |> Map.delete(:resultOffset)
    |> Map.put(:outStatistics, to_aggregate_form(aggregates))
  end

  defp to_aggregate_form(aggregates) do
    Enum.map(
      aggregates,
      fn aggregate ->
        %{
          statisticType: aggregate.type,
          onStatisticField: aggregate.field,
          outStatisticFieldName: aggregate.name
        }
      end
    )
    |> :json.encode()
    |> to_string()
  end

  defp where(nil), do: "1=1"
  defp where(filter), do: filter

  defp out_fields(nil), do: "*"
  defp out_fields(fields), do: Enum.join(fields, ",")

  defp version_from_self(%{"currentVersion" => version}) do
    with [year_string, release_string] <- String.split(version, "."),
         year when not is_nil(year) <- Utils.to_integer(year_string),
         release when not is_nil(release) <- Utils.to_integer(release_string) do
      {year, release}
    else
      _ -> :unknown
    end
  end

  defp version_from_self(_), do: :unknown

  defp name_from_self(%{"name" => name}) when is_binary(name), do: name
  defp name_from_self(_), do: :unknown

  defp type_from_self(self) do
    cond do
      Map.get(self, "portalDeploymentType") != nil -> :enterprise
      String.ends_with?(Map.get(self, "portalHostname", ""), "arcgis.com") -> :online
      true -> :other
    end
  end

  defp help_url_from_self(self) do
    self
    |> Map.get("helpBase")
    |> parse_url()
  end

  defp cdn_url_from_self(self) do
    self
    |> Map.get("cdnUrl")
    |> parse_url()
  end

  defp helper_services_from_self(%{"helperServices" => %{} = services}) do
    services
    |> Enum.reduce(
      %{},
      fn {key, value}, acc -> add_helper_service(key, value, acc) end
    )
  end

  defp helper_services_from_self(_self), do: %{}

  defp properties_from_self(%{"portalProperties" => %{} = properties}), do: properties
  defp properties_from_self(_self), do: %{}

  defp add_helper_service(key, %{} = value, acc) do
    case as_helper_service(value) do
      %ArcGIS.Portal.HelperService{} = service -> Map.put(acc, key, service)
      _ -> acc
    end
  end

  defp add_helper_service(key, [primary | auxiliary], acc) do
    case as_helper_service(primary) do
      %ArcGIS.Portal.HelperService{} = service ->
        auxiliary_services = Enum.reduce(auxiliary, [], &add_auxiliary_service/2)
        Map.put(acc, key, %{service | auxiliary: auxiliary_services})

      _ ->
        acc
    end
  end

  defp add_auxiliary_service(value, list) do
    case as_helper_service(value) do
      %ArcGIS.Portal.HelperService{} = service ->
        list ++ [Map.take(service, [:url, :parameters])]

      _ ->
        list
    end
  end

  defp as_helper_service(value) do
    with %{"url" => url_string} <- value,
         url when url != :unknown <- parse_url(url_string) do
      %ArcGIS.Portal.HelperService{
        url: url,
        parameters: Map.delete(value, "url")
      }
    else
      _ -> nil
    end
  end

  defp parse_url(nil), do: :unknown

  defp parse_url(url_string) do
    case URI.new(url_string) do
      {:ok, url} -> url
      _ -> :unknown
    end
  end
end
