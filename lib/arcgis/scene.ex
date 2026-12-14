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

defmodule ArcGIS.Scene do
  @moduledoc "Access to layers in an ArcGIS scene service."

  alias ArcGIS.Portal
  alias ArcGIS.Scene.Service

  @doc "Returns the layer metadata listed by a scene service."
  @spec layers(Service.t(), Portal.request_options()) :: {:ok, [map()]} | {:error, term()}
  def layers(%Service{} = service, options \\ []) do
    case Service.get(service, nil, options) do
      {:ok, %{"layers" => layers}} when is_list(layers) -> {:ok, layers}
      {:ok, response} -> {:error, {:invalid_scene_service_response, response}}
      {:error, _} = error -> error
    end
  end

  @doc "Returns the metadata for a scene service layer."
  @spec layer(Service.t(), non_neg_integer(), Portal.request_options()) ::
          {:ok, term()} | {:error, term()}
  def layer(service, layer_id, options \\ [])

  def layer(%Service{} = service, layer_id, options)
      when is_integer(layer_id) and layer_id >= 0 do
    Service.get(service, "/layers/#{layer_id}", options)
  end

  def layer(%Service{}, _layer_id, _options), do: {:error, :invalid_scene_layer_id}
end
