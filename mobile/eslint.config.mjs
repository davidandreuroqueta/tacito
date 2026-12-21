import typescript from "typescript-eslint";

export default typescript.config(
  { ignores: ["node_modules", "android", "ios", "dist", ".expo", "coverage", "expo-env.d.ts"] },
  ...typescript.configs.strict,
  ...typescript.configs.stylistic,
  {
    linterOptions: { noInlineConfig: true, reportUnusedDisableDirectives: "error" },
    rules: {
      complexity: ["error", 10],
      "max-lines": ["error", 300],
      "max-params": ["error", 5],
      "no-warning-comments": ["error", { terms: [""], location: "anywhere" }],
      "@typescript-eslint/consistent-type-definitions": ["error", "type"],
    },
  },
);
