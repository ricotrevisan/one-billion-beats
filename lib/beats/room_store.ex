defmodule Beats.RoomStore do
  @moduledoc """
  One checksummed snapshot per edited room, written only by Beats.Rooms.
  A restart restores revisions, derives counts and never reuses the epoch.
  """

  def load!(:memory), do: %{}

  def load!(dir) do
    File.mkdir_p!(dir)

    for name <- File.ls!(dir), String.ends_with?(name, ".room"), into: %{} do
      read!(Path.join(dir, name))
    end
  end

  def save!(:memory, _, _), do: :ok

  def save!(dir, id, %{bits: bits, revision: revision}) do
    path = Path.join(dir, "#{id}.room")
    tmp = path <> ".tmp"
    data = <<"OBB1", id::32, revision::64, bits::128>>

    # Sync the contents before replacing the previous file, then sync the rename.
    File.write!(tmp, <<data::binary, :erlang.crc32(data)::32>>, [:sync])
    File.rename!(tmp, path)
    File.open!(dir, [:read, :raw, :directory], fn fd -> :ok = :file.sync(fd) end)
  end

  defp read!(path) do
    with <<data::binary-size(32), crc::32>> <- File.read!(path),
         ^crc <- :erlang.crc32(data),
         <<"OBB1", id::32, revision::64, bits::128>> <- data,
         true <- id in 1..Beats.Rooms.last() and revision > 0,
         true <- Path.basename(path) == "#{id}.room" do
      count = Enum.sum(Integer.digits(bits, 2))

      {id, %{bits: bits, revision: revision, count: count}}
    else
      _ -> raise "Invalid room snapshot: #{path}"
    end
  end
end
