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

defmodule ArcGIS.User do
  @moduledoc "User accounts hosted by an ArcGIS organisation."

  alias ArcGIS.Portal
  alias ArcGIS.Timestamps
  alias ArcGIS.User.{Culture, Group, Role}

  # not included:
  #   * favGroupId
  #   * categories
  #   * mfaEnabled
  #   * mfaEnformcementExempt
  #   * udn
  #   * preferredView
  #   * idpUsername
  #   * emailStatus
  defstruct [
    :id,
    :access,
    :culture,
    :description,
    :email,
    :groups,
    :license,
    :name,
    :org_id,
    :privileges,
    :provider,
    :region,
    :role,
    :storage_usage,
    :storage_quota,
    :tags,
    :thumbnail,
    :timestamps,
    :user_type
  ]

  @type names :: %{
          user: String.t(),
          full: String.t(),
          first: String.t(),
          last: String.t()
        }

  @type t :: %__MODULE__{
          id: Portal.id(),
          access: String.t(),
          culture: Culture.t(),
          description: String.t(),
          email: String.t(),
          groups: [Group.t()],
          license: String.t() | nil,
          name: names(),
          org_id: Portal.id(),
          privileges: [String.t()],
          provider: String.t(),
          region: String.t(),
          role: Role.t(),
          storage_usage: non_neg_integer(),
          storage_quota: non_neg_integer(),
          tags: [String.t()],
          thumbnail: String.t(),
          timestamps: Timestamps.t(),
          user_type: String.t()
        }

  @spec from_token(Portal.t(), token :: String.t()) :: {:ok, t()} | {:error, term}
  @doc """
  Given a portal and an auth token, returns the information related to the user account
  associated with the token, if any.
  """
  def from_token(%Portal{} = portal, token) when is_binary(token) do
    resource = "/community/self"
    form_data = %{}
    options = [auth_token: token]

    case Portal.post(portal, resource, form_data, options) do
      {:ok, user} -> {:ok, from_map(user)}
      error -> error
    end
  end

  @doc "Returns the portal username associated with an authentication token."
  @spec username_from_token(Portal.t(), String.t() | nil) :: {:ok, String.t()} | {:error, term()}
  def username_from_token(portal, token) when is_binary(token) do
    with {:ok, user} <- from_token(portal, token) do
      case user.name.user do
        username when is_binary(username) and username != "" -> {:ok, username}
        _ -> {:error, "Token did not identify a portal user"}
      end
    end
  end

  def username_from_token(_, nil), do: {:error, "An authentication token is required"}

  @spec subscriptions(Portal.t(), token :: String.t()) :: {:ok, map()} | {:error, term}
  @doc """
  Fetches subscription associated with the provided authorization token.
  """
  def subscriptions(%Portal{} = portal, token) when is_binary(token) do
    case Portal.self(portal, auth_token: token) do
      {:ok, %{"subscriptionInfo" => info}} -> info
      {:ok, _} -> %{}
      error -> error
    end
  end

  @spec can?(t(), privilege :: String.t()) :: boolean()
  @doc "Checks if a user has a given privilege"
  def can?(%__MODULE__{privileges: privileges}, privilege) do
    Enum.member?(privileges, privilege)
  end

  @spec generate_token(
          Portal.t(),
          username :: String.t(),
          password :: String.t(),
          options :: [Portal.request_option() | {:referer, String.t()}]
        ) ::
          {:ok, String.t()} | {:error, String.t()}
  @doc """
  Generates a token for a given user on a portal. If to be used with a web frontend,
  pass in `referer` value via the `options` parameter.
  """
  def generate_token(%Portal{} = portal, username, password, options \\ []) do
    resource = "/generateToken"

    form_data =
      %{
        username: username,
        password: password,
        client: ArcGIS.client_id() || "referer",
        referer: referer(portal, options)
      }

    case Portal.post(portal, resource, form_data) do
      {:ok, %{"token" => token}} -> {:ok, token}
      {:error, _error} = error -> error
      _ -> {:error, "Unable to generate token"}
    end
  end

  defp referer(portal, options) do
    Keyword.get(options, :referer, portal.base_url)
  end

  defp from_map(raw) do
    Map.get(raw, "", "")

    %__MODULE__{
      id: Map.get(raw, "id"),
      access: Map.get(raw, "access", ""),
      culture: Culture.new(raw),
      description: Map.get(raw, "description", ""),
      email: Map.get(raw, "email", ""),
      groups: Group.new(raw),
      name: names_from_map(raw),
      org_id: Map.get(raw, "orgId", ""),
      privileges: Map.get(raw, "privileges", []),
      provider: Map.get(raw, "provider", ""),
      # Should region be in culture?
      region: Map.get(raw, "region", ""),
      role: Role.new(raw),
      storage_usage: Map.get(raw, "storageUsage", 0),
      storage_quota: Map.get(raw, "storageQuota", 0),
      tags: Map.get(raw, "tags", []),
      thumbnail: Map.get(raw, "thumbnail", []),
      timestamps: timestamps_from_map(raw),
      license: Map.get(raw, "userLincenseTypeId"),
      user_type: Map.get(raw, "userType", "")
    }
  end

  defp timestamps_from_map(raw) do
    %Timestamps{
      created: Map.get(raw, "created"),
      last_access: Map.get(raw, "lastLogin"),
      modified: Map.get(raw, "modified")
    }
  end

  defp names_from_map(raw) do
    %{
      user: Map.get(raw, "username", ""),
      full: Map.get(raw, "fullName", ""),
      first: Map.get(raw, "firstName", ""),
      last: Map.get(raw, "lastName", "")
    }
  end
end
