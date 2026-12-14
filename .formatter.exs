spark_locals_without_parens = [
  handler: 1,
  join: 1,
  join: 2,
  name: 1,
  operation: 1,
  operation: 2,
  opts: 1,
  payload: 1,
  plug: 1,
  plug: 2,
  plug: 3,
  prefix: 1,
  replies: 1,
  schema_namespace: 1,
  schema_prefix: 1,
  shared_schemas: 1,
  shared_schemas: 2,
  spec: 1,
  subscription: 1,
  subscription: 2
]

[
  import_deps: [:jsv, :phoenix, :spark],
  plugins: [Spark.Formatter, Styler],
  line_length: 98,
  inputs: ["{mix,.formatter,.credo}.exs", "{config,lib,test}/**/*.{ex,exs}"],
  locals_without_parens: spark_locals_without_parens,
  export: [locals_without_parens: spark_locals_without_parens]
]
