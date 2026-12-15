defmodule Beats.HttpTest do
  use ExUnit.Case
  alias Beats.Rooms

  setup do
    {:ok, {_, port}} = Beats.Endpoint.server_info(:http)
    {:ok, base: "http://127.0.0.1:#{port}/rooms"}
  end

  test "page boundaries and room navigation", %{base: base} do
    for id <- [0, 7_812_501, "abc"] do
      assert Req.get!("#{base}/#{id}").status == 404
    end

    page = Req.get!("#{base}/7812500").body
    assert page =~ "1,000,000,000"
    assert length(Regex.scan(~r/role="checkbox"/, page)) == 128
    assert page =~ ~s(href="/rooms/1")
  end

  test "A and B agree, C is isolated, reconnect receives current state without a new edit", %{
    base: base
  } do
    url = base <> "/42"
    page = Req.get!(url)
    [_, csrf] = Regex.run(~r/name="csrf-token" content="([^"]+)"/, page.body)
    [cookie | _] = Req.Response.get_header(page, "set-cookie")
    headers = [{"cookie", hd(String.split(cookie, ";"))}, {"x-csrf-token", csrf}]
    a = open(url)
    b = open(url)
    c = open(base <> "/43")
    assert %{"epoch" => epoch, "revision" => 0, "c0" => false} = initial = patch(a)
    assert initial == patch(b)
    assert initial == patch(c)
    data = %{epoch: epoch, revision: 0, offset: 0, value: true}
    post = fn payload -> Req.post!(url <> "/cells", json: payload, headers: headers).status end
    assert post.(%{data | offset: 128}) == 400
    assert post.(data) == 204
    assert %{"revision" => 1, "count" => 1, "c0" => true} = first = patch(a)
    refute Map.has_key?(first, "c1")
    assert patch(b) == first
    assert post.(data) == 409
    Req.cancel_async_response(b)
    assert post.(%{data | revision: 1, value: false}) == 204
    assert %{"revision" => 2, "c0" => false} = patch(a)
    again = open(url)
    assert %{"revision" => 2, "c0" => false, "count" => 0} = patch(again)
    assert :ok = Rooms.set(43, 127, true, epoch, 0)
    assert %{"revision" => 1, "c127" => true} = patch(c)
    for response <- [a, again, c], do: Req.cancel_async_response(response)
  end

  @tag :tmp_dir
  test "store restart keeps edits, ends old streams and rejects the old epoch", %{
    base: base,
    tmp_dir: dir
  } do
    previous = Application.fetch_env!(:beats, :data_dir)
    on_exit(fn -> restart_rooms(previous) end)
    restart_rooms(dir)

    url = base <> "/51"
    stream = open(url)
    %{"epoch" => old} = patch(stream)
    assert :ok = Rooms.set(51, 1, false, old, 0)
    assert File.ls!(dir) == []
    assert :ok = Rooms.set(51, 1, true, old, 0)
    assert %{51 => %{bits: 2, revision: 1}} = Beats.RoomStore.load!(dir)
    assert %{"count" => 1} = patch(stream)
    restart_rooms(dir)
    assert [:done] == message(stream)
    fresh = open(url)
    assert %{"count" => 1, "revision" => 1, "c1" => true, "epoch" => new} = patch(fresh)
    refute old == new
    assert :stale = Rooms.set(51, 1, false, old, 1)
    assert :ok = Rooms.set(51, 1, false, new, 1)
    assert %{"count" => 0, "revision" => 2, "c1" => false} = patch(fresh)
    Req.cancel_async_response(fresh)
  end

  defp restart_rooms(dir) do
    :ok = Supervisor.terminate_child(Beats.Supervisor, Rooms)
    Application.put_env(:beats, :data_dir, dir)
    {:ok, _} = Supervisor.restart_child(Beats.Supervisor, Rooms)
  end

  defp open(url) do
    assert %{status: 200} = response = Req.get!(url <> "/stream", into: :self, retry: false)
    response
  end

  defp message(response) do
    ref = response.body.ref
    assert_receive {^ref, _} = msg, 2000
    {:ok, parts} = Req.parse_message(response, msg)
    parts
  end

  defp patch(response) do
    [{:data, data}] = message(response)
    assert data =~ "datastar-patch-signals"
    [_, json] = Regex.run(~r/data: ?signals (.*)/, data)
    Jason.decode!(json)
  end
end
