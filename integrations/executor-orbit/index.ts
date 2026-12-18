import { string, defineApp, json, object, query, router, type QueryContext } from "apps";
import { assemblePackage } from "./package.js";
import { preview } from "./preview/index.js";

const requirements = {};
type Query = QueryContext<typeof requirements>;

const validatePackage = query(
  {
    description:
      "Check an Orbit app package (the files of an Executor app named \"Orbit · <Name>\") before you deploy it: pass " +
      "every source file as { path, content }. Assembles orbit.json's manifest with a placeholder id and ui/index.html " +
      "as web.html, then runs the manifest check. Returns { valid, issues: [{ path, message }], designIssues, publicPaths }; " +
      "fix every issue and every design error. Stores nothing. The orbit skill \"orbit-app\" has the format.",
    input: object({ files: json() }),
  },
  async (_ctx: Query, { files }) => checkPackage(files),
);

export function checkPackage(files: unknown) {
  const { valid, issues, designIssues, publicPaths } = assemblePackage(files);
  return { valid, issues, designIssues, publicPaths };
}

const previewWidgets = query(
  {
    description:
      "Preview Orbit widgets from files (as for validate) or a complete manifest. Returns issues and previews with " +
      "a PNG image and measured findings per family. Defaults to declared layouts and synthetic data. Optionally pass " +
      "families (an array of family names, or null for the declared ones), data (key to sample string, number or null), now (ISO date), locale (BCP 47, default de-DE) and device: \"max\" " +
      "(default, 6.7-inch iPhones: small 170×170, medium 364×170, large 364×382, extra large portrait 364×594 pt), \"standard\" " +
      "(6.1-inch: 158×158, 338×158, 338×354, 338×550, circular 72×72, rectangular 160×72) or \"duo\" (iPhone Duo: 158×158, " +
      "334×158, 334×354, 334×550; the inner display scales these 1.2 times). Findings name their check in rule, with severity warning or info. Findings with dynamicType " +
      "xxxLarge come from a second pass at the largest standard Dynamic Type size per text style. SF Symbols use placeholders. Stores nothing.",
    input: object({
      // json, not array(string()), so that null (no filter) decodes; preview() checks the items.
      files: json().optional(), manifest: json().optional(), families: json().optional(),
      data: json().optional(), now: string().optional(), locale: string().optional(), device: string().optional(),
    }),
  },
  async (_ctx: Query, input) => preview(input),
);

export default defineApp(requirements, {
  tools: router(
    { validate: validatePackage, preview: previewWidgets },
    {
      title: "Orbit",
      description: "The owner's personal iOS app Orbit.",
    },
  ),
});
