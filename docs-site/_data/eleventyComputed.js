import path from "node:path";
import { pageUrl, titleOf } from "../lib.js";

const docsDir = path.resolve(import.meta.dirname, "../../docs");
const file = (data) => path.resolve(import.meta.dirname, "..", data.page.inputPath);

export default {
  layout: () => "base.njk",
  title: (data) => titleOf(file(data)),
  permalink: (data) => pageUrl(path.relative(docsDir, file(data))),
};
