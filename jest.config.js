const { jestConfig } = require("@salesforce/sfdx-lwc-jest/config");

module.exports = {
  ...jestConfig,
  moduleNameMapper: {
    ...jestConfig.moduleNameMapper,
    // CSS-only shared module has no JS entry the resolver can find.
    "^c/alumniTheme$": "<rootDir>/jest-mocks/alumniTheme.js",
    // Site path prefix; sfdx-lwc-jest has no stub for @salesforce/community.
    "^@salesforce/community/basePath$": "<rootDir>/jest-mocks/basePath.js"
  },
  modulePathIgnorePatterns: ["<rootDir>/.localdevserver"]
};
