import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

test("mobile tabs reserve the badge footprint inside the measured bar", () => {
  for (const path of ["components/CoachTabs.jsx", "pages/Client.jsx", "pages/ClientPreview.jsx"]) {
    const source = readFileSync(new URL("../" + path, import.meta.url), "utf8");
    assert.match(source, /<nav\b[^>]*className="[^"]*bottom-0[^"]*mobile-tab-bar/, path);
  }
  const css = readFileSync(new URL("../index.css", import.meta.url), "utf8");
  const [, floor, extra] = css.match(/\.mobile-tab-bar\s*\{\s*padding-bottom: max\((\d+)px, calc\(env\(safe-area-inset-bottom, 0px\) \+ (\d+)px\)\)/);
  // 42px badge, offset 16px from the viewport edge or above the home indicator.
  for (const inset of [0, 21, 34]) {
    const reserved = Math.max(Number(floor), inset + Number(extra));
    assert.ok(reserved >= Math.max(16, inset) + 42 + 6);
  }
});
