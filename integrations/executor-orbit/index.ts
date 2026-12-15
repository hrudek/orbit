import { defineApp, json, object, query, router, type QueryContext } from "apps";
import { assemblePackage } from "./package.js";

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

export default defineApp(requirements, {
  tools: router(
    { validate: validatePackage },
    {
      title: "Orbit",
      description: "The owner's personal iOS app Orbit.",
    },
  ),
});
