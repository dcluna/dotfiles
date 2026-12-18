// Standalone ESLint flat config for unique-operation-name across .gql files.
// Usage: npx eslint --config <path-to-this-file> <files...>
//
// Requires: @graphql-eslint/eslint-plugin installed in the project.
// Note: @graphql-eslint v4 needs minimatch >=5. If the project pins minimatch
// to v4, install v5 nested: cd node_modules/@graphql-eslint/eslint-plugin && npm install minimatch@5 --no-save

const { createRequire } = require("module");
const path = require("path");

const projectRequire = createRequire(path.join(process.cwd(), "package.json"));
const graphqlEslint = projectRequire("@graphql-eslint/eslint-plugin");

module.exports = [
  {
    files: ["**/*.gql", "**/*.graphql"],
    languageOptions: {
      parser: graphqlEslint,
      parserOptions: {
        graphQLConfig: {
          documents: "src/**/*.gql",
        },
      },
    },
    plugins: {
      "@graphql-eslint": graphqlEslint,
    },
    rules: {
      "@graphql-eslint/unique-operation-name": "error",
    },
  },
];
