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

defmodule ArcGIS.Test.Portal do
  use ArcGIS.Test.Helper, async: true
  doctest ArcGIS.Portal

  describe "derfault_portal/1" do
    test "returns a default is nothing is configured" do
      Application.delete_env(:arcgis, :portal)
      assert %ArcGIS.Portal{} = ArcGIS.Portal.default_portal()
    end

    test "returns the configured portal" do
      Application.put_env(:arcgis, :portal, %ArcGIS.Portal{
        base_url: URI.parse("https://example.com"),
        type: :custom
      })

      assert %ArcGIS.Portal{base_url: %URI{host: "example.com"}, type: :custom} =
               ArcGIS.Portal.default_portal()
    end
  end

  test "discover/1 returns a %Portal{} with full information" do
    Req.Test.stub(ArcGIS, fn conn ->
      assert(conn.request_path == "/sharing/rest/portals/self")
      Req.Test.json(conn, Fixtures.Network.json("portal_self"))
    end)

    assert ArcGIS.Portal.discover(Fixtures.portal()) == {:ok, Fixtures.portal(:discovered)}
  end

  describe "item/get" do
    test "An item deserializes properly" do
      Req.Test.stub(
        ArcGIS,
        fn conn ->
          {:ok, response} = ArcGIS.Test.Fixtures.Network.common_response(conn)
          response
        end
      )

      assert {:ok,
              %ArcGIS.Portal.Item{
                id: "66a0fa165d1649ce8048e64e3fb61504",
                title: "Testing Async",
                spatial_reference: %ArcGIS.SpatialReference{wkid: 102_100},
                proxyFilter: nil,
                scoreCompleteness: 16
              }} = ArcGIS.Portal.Item.get(Fixtures.portal(), "test-feature-service")
    end
  end

  describe "item/update" do
    test "An item serializes properly and passes the Req's encoder" do
      Req.Test.stub(
        ArcGIS,
        fn conn ->
          case ArcGIS.Test.Fixtures.Network.common_response(conn) do
            {:ok, response} ->
              response

            {:no_common_match, conn} ->
              assert conn.method == "POST"

              assert conn.request_path ==
                       "/sharing/rest/content/users/urban_aaron_dev/items/66a0fa165d1649ce8048e64e3fb61504/update"

              assert conn.body_params["spatialReference"] == "102100"
              assert conn.body_params["typeKeywords"] == "Urban,Urban-Model"
              assert conn.query_params["clearEmptyFields"] == "true"

              assert conn.body_params["extent"] ==
                       "5.952605381842136, 45.82037021294237, 10.49172963042796, 47.81009886898107"

              refute Map.has_key?(conn.body_params, "type")
              refute Map.has_key?(conn.body_params, "counts")
              refute Map.has_key?(conn.body_params, "timestamps")
              refute Map.has_key?(conn.body_params, "proxyFilter")
              refute Map.has_key?(conn.body_params, "url")

              Req.Test.json(conn, %{
                "id" => "66a0fa165d1649ce8048e64e3fb61504",
                "success" => true
              })
          end
        end
      )

      {:ok, item} = ArcGIS.Portal.Item.get(Fixtures.portal(), "test-feature-service")
      item = %{item | url: nil}

      assert ArcGIS.Portal.Item.update(Fixtures.portal(), item, params: %{clearEmptyFields: true}) ==
               %{failures: [], updates: ["66a0fa165d1649ce8048e64e3fb61504"]}
    end
  end

  test "portal URL helper builds encoded user resources" do
    assert ArcGIS.Portal.user_resource_path("owner/name", ["folder id", "items"]) ==
             "/content/users/owner%2Fname/folder%20id/items"
  end

  test "sharing_resource_url resolves sharing paths and preserves absolute URLs" do
    portal = %{Fixtures.portal() | base_url: URI.parse("https://example.com/arcgis")}
    resource = "/content/users/owner%2Fname/items/one/status"

    assert ArcGIS.Portal.sharing_resource_url(portal, resource) ==
             URI.parse("https://example.com/arcgis/sharing/rest" <> resource)

    absolute = URI.parse("https://other.example.com/rest/services/test?f=json")
    assert ArcGIS.Portal.sharing_resource_url(portal, absolute) == absolute
    assert ArcGIS.Portal.sharing_resource_url(portal, URI.to_string(absolute)) == absolute
  end

  describe "item/publish" do
    alias ArcGIS.Portal.Item.{PublishParameters, PublishResult}

    test "publishes an item and returns a job for each service" do
      item = %ArcGIS.Portal.Item{id: "source-id", owner: "owner/name"}

      response = %{
        "services" => [
          %{
            "serviceItemId" => "one",
            "serviceurl" => "https://example.com/service",
            "jobId" => "job+1",
            "type" => "Feature Service"
          },
          %{"serviceItemId" => "two", "jobId" => "job-2"}
        ]
      }

      Req.Test.stub(ArcGIS, fn conn ->
        assert conn.method == "POST"
        assert conn.request_path == "/sharing/rest/content/users/owner%2Fname/folder%20id/publish"
        assert Plug.Conn.get_req_header(conn, "x-esri-authorization") == ["Bearer token"]
        assert conn.body_params["itemId"] == "source-id"
        assert conn.body_params["filetype"] == "csv"
        assert conn.body_params["deleteSourceItemUponCompletion"] == "false"
        assert conn.body_params["buildInitialCache"] == "false"
        assert conn.body_params["outputType"] == "sceneService"
        assert conn.body_params["itemIdToCreate"] == "new-id"
        refute Map.has_key?(conn.body_params, "folderId")
        assert JSON.decode!(conn.body_params["publishParameters"]) == %{"name" => "service"}
        Req.Test.json(conn, response)
      end)

      assert {:ok,
              [
                %PublishResult{
                  item_id: "one",
                  url: "https://example.com/service",
                  job: %ArcGIS.AsyncJob{status: :pending, url: job_url},
                  response: ^response
                },
                %PublishResult{item_id: "two", url: nil, job: %ArcGIS.AsyncJob{}}
              ]} =
               ArcGIS.Portal.Item.publish(
                 Fixtures.portal(),
                 item,
                 %PublishParameters{
                   file_type: "csv",
                   publish_parameters: %{name: "service"},
                   output_type: "sceneService",
                   build_initial_cache: false,
                   delete_source_item_upon_completion: false,
                   item_id_to_create: "new-id",
                   folder_id: "folder id"
                 },
                 auth_token: "token"
               )

      uri = URI.parse(job_url)
      assert uri.path == "/sharing/rest/content/users/owner%2Fname/items/one/status"
      assert URI.decode_query(uri.query) == %{"jobType" => "publish", "jobId" => "job+1"}
    end

    test "allows optional publish parameters to be omitted and propagates errors" do
      item = %ArcGIS.Portal.Item{id: "source-id", owner: "owner"}

      Req.Test.stub(ArcGIS, fn conn ->
        assert conn.request_path == "/sharing/rest/content/users/owner/publish"
        refute Map.has_key?(conn.body_params, "publishParameters")
        Req.Test.json(conn, %{"error" => %{"code" => 400, "message" => "Cannot publish"}})
      end)

      assert {:error, "Cannot publish"} =
               ArcGIS.Portal.Item.publish(Fixtures.portal(), item, %PublishParameters{
                 file_type: "serviceDefinition"
               })
    end

    test "preserves already encoded publish parameters" do
      item = %ArcGIS.Portal.Item{id: "source-id", owner: "owner"}

      Req.Test.stub(ArcGIS, fn conn ->
        assert conn.body_params["publishParameters"] == ~s({"name":"service"})
        Req.Test.json(conn, %{"services" => [%{"serviceItemId" => "id", "jobId" => "job"}]})
      end)

      assert {:ok, [%PublishResult{item_id: "id"}]} =
               ArcGIS.Portal.Item.publish(Fixtures.portal(), item, %PublishParameters{
                 file_type: "csv",
                 publish_parameters: ~s({"name":"service"})
               })
    end

    test "preserves a malformed response with allocated item IDs" do
      item = %ArcGIS.Portal.Item{id: "source-id", owner: "owner"}

      response = %{
        "services" => [
          %{"serviceItemId" => "first", "jobId" => "job"},
          %{"serviceItemId" => "second"},
          %{"serviceItemId" => "third", "jobId" => "job"}
        ]
      }

      Req.Test.stub(ArcGIS, fn conn -> Req.Test.json(conn, response) end)

      assert {:error, {:invalid_publish_response, ^response}} =
               ArcGIS.Portal.Item.publish(Fixtures.portal(), item, %PublishParameters{})
    end

    test "rejects an empty service list" do
      response = %{"services" => []}
      Req.Test.stub(ArcGIS, fn conn -> Req.Test.json(conn, response) end)

      assert {:error, {:invalid_publish_response, ^response}} =
               ArcGIS.Portal.Item.publish(
                 Fixtures.portal(),
                 %ArcGIS.Portal.Item{id: "source-id", owner: "owner"},
                 %PublishParameters{}
               )
    end

    test "rejects a service-level failure while preserving its item ID" do
      response = %{
        "services" => [%{"serviceItemId" => "id", "jobId" => "job", "success" => false}]
      }

      Req.Test.stub(ArcGIS, fn conn -> Req.Test.json(conn, response) end)

      assert {:error, {:invalid_publish_response, ^response}} =
               ArcGIS.Portal.Item.publish(
                 Fixtures.portal(),
                 %ArcGIS.Portal.Item{id: "source-id", owner: "owner"},
                 %PublishParameters{}
               )
    end

    test "rejects items without an ID or owner" do
      assert {:error, :invalid_publish_item} =
               ArcGIS.Portal.Item.publish(
                 Fixtures.portal(),
                 %ArcGIS.Portal.Item{owner: "owner"},
                 %PublishParameters{}
               )

      assert {:error, :invalid_publish_item} =
               ArcGIS.Portal.Item.publish(
                 Fixtures.portal(),
                 %ArcGIS.Portal.Item{id: "source"},
                 %PublishParameters{}
               )
    end
  end

  describe "scene service" do
    test "fetches the service's layer list and individual layer metadata" do
      scene = %ArcGIS.Scene.Service{
        portal: Fixtures.portal(),
        id: "scene-id",
        owner: "owner",
        url: "https://example.com/arcgis/rest/services/scene/SceneServer"
      }

      Req.Test.stub(ArcGIS, fn conn ->
        assert conn.method == "GET"
        assert conn.query_params["f"] == "json"
        assert Plug.Conn.get_req_header(conn, "x-esri-authorization") == ["Bearer token"]

        case conn.request_path do
          "/arcgis/rest/services/scene/SceneServer" ->
            Req.Test.json(conn, %{"layers" => [%{"id" => 2, "name" => "Buildings"}]})

          "/arcgis/rest/services/scene/SceneServer/layers/2" ->
            Req.Test.json(conn, %{"id" => 2, "store" => %{"rootNode" => "./nodes/root"}})
        end
      end)

      assert {:ok, [%{"id" => 2, "name" => "Buildings"}]} =
               ArcGIS.Scene.layers(scene, auth_token: "token")

      assert {:ok, %{"id" => 2, "store" => %{"rootNode" => "./nodes/root"}}} =
               ArcGIS.Scene.layer(scene, 2, auth_token: "token")
    end

    test "reports invalid scene metadata and service errors" do
      scene = %ArcGIS.Scene.Service{
        portal: Fixtures.portal(),
        id: "scene-id",
        owner: "owner",
        url: "https://example.com/arcgis/rest/services/scene/SceneServer"
      }

      assert {:error, :invalid_scene_layer_id} = ArcGIS.Scene.layer(scene, -1)

      assert {:error, {:invalid_scene_service_url, "not-a-url"}} =
               ArcGIS.Scene.layers(%{scene | url: "not-a-url"})

      Req.Test.stub(ArcGIS, fn conn -> Req.Test.json(conn, %{"name" => "scene"}) end)

      assert {:error, {:invalid_scene_service_response, %{"name" => "scene"}}} =
               ArcGIS.Scene.layers(scene)

      Req.Test.stub(ArcGIS, fn conn ->
        Req.Test.json(conn, %{"error" => %{"code" => 404, "message" => "Layer not found"}})
      end)

      assert {:error, "Layer not found"} = ArcGIS.Scene.layer(scene, 2)
    end

    test "publishes and returns a scene and a pollable job" do
      portal = Fixtures.portal()
      item = %ArcGIS.Portal.Item{id: "feature", owner: "owner name"}
      parameters = %{name: "scene", targetSR: %{wkid: 4326}}

      Req.Test.stub(ArcGIS, fn conn ->
        case conn.method do
          "POST" ->
            assert conn.request_path ==
                     "/sharing/rest/content/users/owner%20name/folder/publish"

            assert conn.body_params["itemId"] == "feature"
            assert conn.body_params["filetype"] == "featureService"
            assert conn.body_params["outputType"] == "sceneService"
            assert conn.body_params["buildInitialCache"] == "false"

            assert JSON.decode!(conn.body_params["publishParameters"]) ==
                     %{"name" => "scene", "targetSR" => %{"wkid" => 4326}}

            Req.Test.json(conn, %{
              "services" => [
                %{
                  "serviceItemId" => "scene-id",
                  "serviceurl" => "https://example.com/arcgis/rest/services/scene/SceneServer",
                  "jobId" => "job+1"
                }
              ]
            })

          "GET" ->
            assert conn.request_path ==
                     "/sharing/rest/content/users/owner%20name/items/scene-id/status"

            assert conn.query_params["jobType"] == "publish"
            assert conn.query_params["jobId"] == "job+1"
            assert Plug.Conn.get_req_header(conn, "x-esri-authorization") == ["Bearer token"]
            Req.Test.json(conn, %{"status" => "completed"})
        end
      end)

      assert {:ok, scene, job} =
               ArcGIS.Scene.Service.publish(portal, item, parameters,
                 folder_id: "folder",
                 build_initial_cache: false,
                 auth_token: "token"
               )

      assert %ArcGIS.Scene.Service{id: "scene-id", owner: "owner name"} = scene
      assert :ok = ArcGIS.AsyncJob.await(job, auth_token: "token", interval: 0)
    end

    test "preserves an allocated item in a malformed publish response" do
      response = %{"services" => [%{"serviceItemId" => "scene-id"}]}

      Req.Test.stub(ArcGIS, fn conn ->
        refute Map.has_key?(conn.body_params, "buildInitialCache")
        Req.Test.json(conn, response)
      end)

      assert {:error,
              {:invalid_scene_publish_response, ^response,
               %ArcGIS.Portal.Item{id: "scene-id", owner: "owner", type: "Scene Service"}}} =
               ArcGIS.Scene.Service.publish(
                 Fixtures.portal(),
                 %ArcGIS.Portal.Item{id: "feature", owner: "owner"},
                 %{}
               )
    end

    test "preserves the response and item when a scene URL is missing" do
      response = %{"services" => [%{"serviceItemId" => "scene-id", "jobId" => "job"}]}
      Req.Test.stub(ArcGIS, fn conn -> Req.Test.json(conn, response) end)

      assert {:error,
              {:invalid_scene_publish_response, ^response,
               %ArcGIS.Portal.Item{id: "scene-id", owner: "owner"}}} =
               ArcGIS.Scene.Service.publish(
                 Fixtures.portal(),
                 %ArcGIS.Portal.Item{id: "feature", owner: "owner"},
                 %{}
               )
    end

    test "returns a cache job with an absolute admin URL" do
      scene = %ArcGIS.Scene.Service{
        portal: Fixtures.portal(),
        id: "scene-id",
        owner: "owner",
        url: "https://example.com/arcgis/rest/services/scene/SceneServer"
      }

      Req.Test.stub(ArcGIS, fn conn ->
        case conn.method do
          "POST" ->
            assert conn.request_path ==
                     "/arcgis/rest/admin/services/scene/SceneServer/rebuildCache"

            assert conn.body_params["layers"] == "0,2"

            Req.Test.json(conn, %{"jobId" => "job-1", "jobUrl" => "jobs/job-1", "success" => true})

          "GET" ->
            assert conn.request_path ==
                     "/arcgis/rest/admin/services/scene/SceneServer/jobs/job-1"

            Req.Test.json(conn, %{"status" => "completed"})
        end
      end)

      assert {:ok,
              %ArcGIS.AsyncJob{
                url: "https://example.com/arcgis/rest/admin/services/scene/SceneServer/jobs/job-1"
              } = job} = ArcGIS.Scene.Service.rebuild_cache(scene, [0, 2])

      assert :ok = ArcGIS.AsyncJob.await(job, interval: 0)
    end

    test "rejects invalid scene URLs and unsuccessful cache responses" do
      scene = %ArcGIS.Scene.Service{
        portal: Fixtures.portal(),
        id: "scene-id",
        owner: "owner",
        url: "https://example.com/not-a-service"
      }

      assert {:error, {:invalid_scene_service_url, _}} =
               ArcGIS.Scene.Service.rebuild_cache(scene, [0])

      scene = %{scene | url: "https://example.com/rest/services/scene/SceneServer"}
      response = %{"jobId" => "job-1", "success" => false}
      Req.Test.stub(ArcGIS, fn conn -> Req.Test.json(conn, response) end)

      assert {:error, {:invalid_cache_rebuild_response, ^response}} =
               ArcGIS.Scene.Service.rebuild_cache(scene, [0])
    end
  end
end
