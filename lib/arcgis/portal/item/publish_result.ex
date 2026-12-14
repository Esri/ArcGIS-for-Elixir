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

defmodule ArcGIS.Portal.Item.PublishResult do
  @moduledoc """
  A published service and its asynchronous publication job.

  `url` may be absent from the response. `response` contains the complete
  publish response, including any additional service information.
  """

  defstruct [:item_id, :url, :job, :response]

  @type t :: %__MODULE__{
          item_id: String.t(),
          url: String.t() | nil,
          job: ArcGIS.AsyncJob.t(),
          response: map()
        }
end
