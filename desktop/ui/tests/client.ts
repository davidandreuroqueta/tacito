import type { Environment } from "vitest/runtime";

const client: Environment = {
  name: "client",
  viteEnvironment: "client",
  setup: () => ({ teardown: () => undefined }),
};

export default client;
