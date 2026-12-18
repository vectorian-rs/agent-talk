defmodule AgentTalk.OSTest do
  use ExUnit.Case, async: true
  alias AgentTalk.OS

  @moduletag :tmp_dir

  test "resolve the physical path without changing the working directory", %{tmp_dir: dir} do
    cwd = File.cwd!()
    target = Path.join(dir, "snapshot with spaces")
    link = Path.join(dir, "alias")
    File.mkdir!(target)
    File.ln_s!(target, link)
    assert OS.realpath(link) == target
    File.rmdir!(target)
    assert OS.realpath(link) == nil
    assert File.cwd!() == cwd
  end

  test "create a private FIFO without replacing an existing entry", %{
    tmp_dir: dir
  } do
    path = Path.join(dir, "stream")
    assert :ok = OS.mkfifo(path)
    stat = File.lstat!(path)
    assert stat.uid == OS.effective_uid()
    assert stat.uid == File.lstat!(dir).uid
    # FIFO, owner read/write only
    assert stat.mode == 0o010600
    assert :error = OS.mkfifo(path)
    File.rm!(path)
    File.ln_s!("absent", path)
    assert :error = OS.mkfifo(path)
    assert File.read_link!(path) == "absent"
    refute File.exists?(Path.join(dir, "absent"))
  end
end
