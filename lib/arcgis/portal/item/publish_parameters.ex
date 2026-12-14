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

defmodule ArcGIS.Portal.Item.PublishParameters do
  @moduledoc "Parameters for publish a portal item to a service. See
  https://developers.arcgis.com/rest/users-groups-and-items/publish-service/ for
  more information."

  defstruct [
    :file_type,
    :text,
    :publish_parameters,
    :output_type,
    :build_initial_cache,
    :delete_source_item_upon_completion,
    :item_id_to_create,
    :folder_id
  ]

  @type t :: %__MODULE__{
          file_type: String.t() | nil,
          text: String.t() | nil,
          publish_parameters: map() | String.t() | nil,
          output_type: String.t() | nil,
          build_initial_cache: boolean() | nil,
          delete_source_item_upon_completion: boolean() | nil,
          item_id_to_create: String.t() | nil,
          folder_id: String.t() | nil
        }
end
