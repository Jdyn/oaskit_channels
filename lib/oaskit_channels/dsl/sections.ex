defmodule OaskitChannels.Dsl.Sections do
  @moduledoc false

  alias OaskitChannels.Dsl.Join
  alias OaskitChannels.Dsl.Operation
  alias OaskitChannels.Dsl.Plug
  alias OaskitChannels.Dsl.SharedSchemas
  alias OaskitChannels.Dsl.Subscription
  alias Spark.Dsl.Entity
  alias Spark.Dsl.Section

  @status {:in, [:ok, :error]}

  @spec channel() :: Section.t()
  def channel do
    %Section{
      name: :channel,
      describe:
        "How the channel's schemas are named in the OpenAPI components, the namespaces it shares with other channels, and the spec they may reference.",
      entities: [shared_schemas()],
      no_depend_modules: [:schema_namespace, :spec],
      schema: [
        name: [
          type: :string,
          doc:
            "The base name of the event-map components `<name>Inbound` and `<name>Outbound`. Defaults to the module's last segment."
        ],
        schema_namespace: [
          type: :atom,
          required: true,
          doc: "Every schema the channel reaches must live under this module."
        ],
        schema_prefix: [
          type: {:custom, __MODULE__, :validate_prefix, []},
          default: "",
          doc:
            "Prefixed to every component name, or nothing by default. Starts with a capital letter; letters and digits only."
        ],
        spec: [
          type: :atom,
          doc:
            "The `Oaskit` spec module that merges the channel. With it, replies and subscriptions may `$ref` the spec's `#/components/`, and are checked against the normalized spec. Inbound payloads never may: they're cast without it."
        ]
      ]
    }
  end

  @spec events() :: Section.t()
  def events do
    %Section{
      name: :events,
      describe: "The channel's join, plugs, operations and subscriptions.",
      top_level?: true,
      entities: [join(), plug(), operation(), subscription()]
    }
  end

  @doc false
  @spec validate_prefix(term()) :: {:ok, String.t()} | {:error, String.t()}
  def validate_prefix(prefix) when is_binary(prefix) do
    if prefix =~ ~r/^(?:[A-Z][A-Za-z0-9]*)?$/ do
      {:ok, prefix}
    else
      {:error, "schema_prefix must start with a capital letter and hold only letters and digits"}
    end
  end

  def validate_prefix(other),
    do: {:error, "schema_prefix must be a string, got: #{inspect(other)}"}

  defp shared_schemas do
    %Entity{
      name: :shared_schemas,
      describe:
        "A namespace outside the channel's schema_namespace whose schemas it may reach, as other channels do: each is named the same by every channel that shares it.",
      target: SharedSchemas,
      args: [:namespace],
      no_depend_modules: [:namespace],
      schema: [
        namespace: [
          type: :atom,
          required: true,
          doc: "The module the shared schemas live under."
        ],
        prefix: [
          type: {:custom, __MODULE__, :validate_prefix, []},
          default: "",
          doc:
            "Prefixed to the component name of every schema under the namespace, or nothing by default. Starts with a capital letter; letters and digits only."
        ]
      ]
    }
  end

  defp join do
    %Entity{
      name: :join,
      describe: "How a client joins the channel. Exactly one per channel.",
      target: Join,
      args: [:handler],
      no_depend_modules: [:handler, :payload, :replies],
      schema: [
        handler: [
          type: {:or, [:atom, {:tuple, [:atom, :atom]}]},
          required: true,
          doc:
            "A local function, or `{Module, :function}`, called as `handler(topic, payload, socket)`. It returns Phoenix's join values."
        ],
        payload: [
          type: :atom,
          doc: "The schema of the join params. Without it, only `{}` is accepted."
        ],
        replies: replies([:ok])
      ]
    }
  end

  defp plug do
    %Entity{
      name: :plug,
      describe:
        "A plug that runs for every inbound event, in declaration order, before validation.",
      target: Plug,
      args: [:module, {:optional, :opts, []}],
      no_depend_modules: [:module],
      schema: [
        module: [type: :atom, required: true, doc: "A module implementing `OaskitChannels.Plug`."],
        opts: [type: :any, default: [], doc: "Passed to the plug's `call/4`."]
      ]
    }
  end

  defp operation do
    %Entity{
      name: :operation,
      describe: "A client-to-server event. The atom is the wire event.",
      target: Operation,
      args: [:event],
      no_depend_modules: [:payload, :replies, :handler],
      schema: [
        event: [type: :atom, required: true, doc: "The wire event."],
        payload: [
          type: :atom,
          doc:
            "The payload's schema. Without it, only `{}` is accepted and the handler gets `nil`."
        ],
        replies: replies([]),
        handler: [
          type: {:tuple, [:atom, :atom]},
          doc:
            "`{Module, :function}`, called as `function(payload, context, socket)`. Defaults to the local function named after the event."
        ]
      ]
    }
  end

  defp subscription do
    %Entity{
      name: :subscription,
      describe: "A server-to-client event. The atom is the wire event.",
      target: Subscription,
      args: [:event],
      no_depend_modules: [:payload],
      schema: [
        event: [type: :atom, required: true, doc: "The wire event."],
        payload: [type: :atom, required: true, doc: "The payload's schema."]
      ]
    }
  end

  defp replies(default) do
    [
      type: {:list, {:or, [@status, {:tuple, [@status, :atom]}]}},
      default: default,
      doc:
        "The replies, as `ok` and `error` entries. A bare `:ok` or `:error` is a reply with an empty body; `ok: Schema` is a body of that schema."
    ]
  end
end
