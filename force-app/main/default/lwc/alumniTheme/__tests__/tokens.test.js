const fs = require("fs");
const path = require("path");

const LWC_DIR = path.resolve(__dirname, "../..");

function cssFiles(dir) {
  return fs.readdirSync(dir, { withFileTypes: true }).flatMap((e) => {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) return e.name === "__tests__" ? [] : cssFiles(p);
    return e.name.endsWith(".css") ? [p] : [];
  });
}

describe("alumniTheme tokens", () => {
  it("defines every --ir-* custom property that any LWC css file uses", () => {
    const theme = fs.readFileSync(
      path.join(LWC_DIR, "alumniTheme/alumniTheme.css"),
      "utf8"
    );
    const defined = new Set(
      [...theme.matchAll(/(--ir-[a-z0-9-]+)\s*:/g)].map((m) => m[1])
    );
    const undefinedUses = [];
    cssFiles(LWC_DIR).forEach((file) => {
      const css = fs.readFileSync(file, "utf8");
      [...css.matchAll(/var\(\s*(--ir-[a-z0-9-]+)/g)].forEach((m) => {
        if (!defined.has(m[1])) {
          undefinedUses.push(`${path.relative(LWC_DIR, file)}: ${m[1]}`);
        }
      });
    });
    expect(undefinedUses).toEqual([]);
  });
});
