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

defmodule ArcGIS.Test.AsyncJob do
  use ArcGIS.Test.Helper

  alias ArcGIS.AsyncJob

  test "polls status-only responses until completion, preserving request options" do
    calls = :atomics.new(1, [])

    response = %{
      "status" => "completed",
      "statusMessage" => "Job Status for jobId: job-1",
      "itemId" => "123",
      "jobInfo" => %{"jobId" => "job-1", "jobType" => "create", "jobUrl" => ""}
    }

    Req.Test.stub(ArcGIS, fn conn ->
      assert conn.request_path == "/items/123/status"
      assert conn.query_params["jobId"] == "job-1"
      assert Plug.Conn.get_req_header(conn, "x-esri-authorization") == ["Bearer token"]

      count = :atomics.add_get(calls, 1, 1)
      status = if count == 1, do: "processing", else: "completed"

      Req.Test.json(conn, Map.put(response, "status", status))
    end)

    job = %AsyncJob{url: "https://example.com/items/123/status"}

    assert {:ok, ^response} =
             AsyncJob.await(job, auth_token: "token", params: %{jobId: "job-1"}, interval: 0)

    assert :atomics.get(calls, 1) == 2
  end

  test "follows an updated status URL and accepts a result response" do
    result = %{"result" => "done"}

    Req.Test.stub(ArcGIS, fn conn ->
      case conn.request_path do
        "/first" ->
          Req.Test.json(conn, %{"status" => "pending", "statusUrl" => "https://example.com/next"})

        "/next" ->
          Req.Test.json(conn, result)
      end
    end)

    assert {:ok, ^result} =
             AsyncJob.await(%AsyncJob{url: "https://example.com/first"}, interval: 0)
  end

  test "returns the parsed status for a failed job" do
    response = %{
      "status" => "failed",
      "statusMessage" => "failed",
      "statusUrl" => "https://example.com/status"
    }

    Req.Test.stub(ArcGIS, fn conn -> Req.Test.json(conn, response) end)

    assert {:error, :job_failed} =
             AsyncJob.await(%AsyncJob{url: "https://example.com/status"}, interval: 0)
  end

  test "returns the unknown status for an unrecognized string" do
    response = %{"status" => "unexpected"}
    Req.Test.stub(ArcGIS, fn conn -> Req.Test.json(conn, response) end)

    assert {:error, :job_failed} =
             AsyncJob.await(%AsyncJob{url: "https://example.com/status"}, interval: 0)
  end

  test "returns the response when the status cannot be parsed" do
    response = %{"status" => 123}
    Req.Test.stub(ArcGIS, fn conn -> Req.Test.json(conn, response) end)

    assert {:error, :job_failed} =
             AsyncJob.await(%AsyncJob{url: "https://example.com/status"}, interval: 0)
  end

  test "returns a timeout while the job remains pending" do
    Req.Test.stub(ArcGIS, fn conn -> Req.Test.json(conn, %{"status" => "processing"}) end)

    assert {:error, :timeout} =
             AsyncJob.await(%AsyncJob{url: "https://example.com/status"},
               timeout: 10,
               interval: 50
             )
  end

  test "bounds the wait even when a status request stalls" do
    test_pid = self()

    Req.Test.stub(ArcGIS, fn conn ->
      send(test_pid, :poll_started)
      Process.sleep(50)
      Req.Test.json(conn, %{"status" => "completed"})
    end)

    assert {:error, :timeout} =
             AsyncJob.await(%AsyncJob{url: "https://example.com/status"},
               timeout: 20,
               interval: 0
             )

    assert_received :poll_started
  end
end
