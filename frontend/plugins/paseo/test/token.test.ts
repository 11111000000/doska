import test from "node:test";
import assert from "node:assert/strict";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { endpointFromFile, tokenFromFile } from "../server/token.js";

test("токен читается из ~/.doska/token", () => {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), "doska-home-"));
  fs.mkdirSync(path.join(home, ".doska"), { recursive: true });
  fs.writeFileSync(path.join(home, ".doska", "token"), "dsk_проба\n");
  assert.equal(tokenFromFile(home), "dsk_проба");
});

test("без файла токен пуст", () => {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), "doska-home-"));
  assert.equal(tokenFromFile(home), "");
});

test("адрес API doska берётся из ~/.doska/url", () => {
  const home = fs.mkdtempSync(path.join(os.tmpdir(), "doska-url-"));
  fs.mkdirSync(path.join(home, ".doska"), { recursive: true });
  fs.writeFileSync(path.join(home, ".doska", "url"), "http://127.0.0.1:8500\n");
  assert.equal(endpointFromFile(home), "http://127.0.0.1:8500");
});
