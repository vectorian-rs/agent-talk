defmodule AgentTalk.Tools.ListNodes do
  @moduledoc """
  List registered members of your ring, including offline members, optionally filtered by role. Also returns your
  inbox's pending_messages, pending_actionable and next_message_id without removing
  messages, even with a role filter. Authenticates and updates only your presence. Host integrations can
  poll this metadata and wake your session; the session receives and handles mail.
  With wait_seconds, a reply is held while no actionable mail is pending, until
  actionable mail arrives, you are evicted, or the server-capped wait elapses; replies
  to waited requests carry waited_seconds (the granted wait, 0 when actionable mail
  was already pending). A status or fyi does not end the wait.
  Each listed node carries online, last_seen, role, name, project and purpose, so you can pick a
  recipient by what it does. Optional project, name and purpose labels update only
  the authenticated caller's own entry.
  """
  use Anubis.Server.Component, type: :tool, name: "list_nodes"

  schema do
    field(:node_id, :string, required: true, description: "Your server-assigned node ID")
    field(:token, :string, required: true, description: "Your private node token")
    field(:role, :string, min_length: 1, max_length: 64, description: "Optional role filter")

    field(:wait_seconds, :integer,
      description:
        "Hold the reply while no actionable mail is pending, up to this many seconds (server caps the wait)"
    )

    field(:project, :string,
      min_length: 1,
      max_length: 128,
      description: "Your repository or project label"
    )

    field(:name, :string,
      min_length: 1,
      max_length: 128,
      description: "Your display name, e.g. hiko / w-1"
    )

    field(:purpose, :string,
      min_length: 1,
      max_length: 128,
      description: "One line describing what you do, so peers can find you by capability"
    )
  end

  @impl true
  def execute(args, frame),
    do: AgentTalk.tool_reply(AgentTalk.Hub.list_nodes(args), frame)
end
