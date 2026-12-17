import { phoneDigits } from "c/alumniSession";

describe("c-alumni-session phoneDigits", () => {
  it.each([
    ["(303) 555-0142", "3035550142"],
    ["+1 303 555 0142", "+13035550142"],
    ["303-555-0100 x12", "3035550100"],
    ["303-555-0100x12", "3035550100"],
    ["303.555.0100 ext. 12", "3035550100"],
    ["303 555 0100 Ext 7", "3035550100"],
    ["303-555-0100 extension 4", "3035550100"],
    ["303-555-0100 #9", "3035550100"],
    ["1-800-662-4357", "18006624357"],
    ["", ""],
    [null, ""],
    ["call us", ""]
  ])("%s gives %s", (input, expected) => {
    expect(phoneDigits(input)).toBe(expected);
  });
});
