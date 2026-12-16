const { jestConfig } = require("@salesforce/sfdx-lwc-jest/config");

module.exports = {
  ...jestConfig,
  moduleNameMapper: {
    ...jestConfig.moduleNameMapper,
    // CSS-only shared module has no JS entry the resolver can find.
    "^c/alumniTheme$": "<rootDir>/jest-mocks/alumniTheme.js"
  },
  modulePathIgnorePatterns: ["<rootDir>/.localdevserver"]
};
