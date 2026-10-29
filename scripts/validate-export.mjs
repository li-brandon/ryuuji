// Validates a Ryuuji library export with Ryuuji Web's strict parser (lib/library-schema.ts).
// Usage: node scripts/validate-export.mjs <export.json> [path/to/ryuuji-web]
// Needs Node 24+ (built-in TypeScript type stripping) and `npm ci` in the ryuuji-web checkout.
import { existsSync, readFileSync } from "node:fs";
import { registerHooks } from "node:module";
import { resolve } from "node:path";
import { pathToFileURL } from "node:url";

const [file, web = "../ryuuji-web"] = process.argv.slice(2);
if (!file) {
  console.error("Usage: node scripts/validate-export.mjs <export.json> [path/to/ryuuji-web]");
  process.exit(2);
}

// The web sources import siblings without extensions ("./types"); resolve them to .ts.
registerHooks({
  resolve(specifier, context, next) {
    if (specifier.startsWith(".") && !/\.[cm]?[jt]s$/.test(specifier) && context.parentURL?.endsWith(".ts")) {
      const candidate = new URL(`${specifier}.ts`, context.parentURL);
      if (existsSync(candidate)) return next(candidate.href, context);
    }
    return next(specifier, context);
  },
});

const { parseLibraryFile } = await import(pathToFileURL(resolve(web, "lib/library-schema.ts")).href);
try {
  const library = parseLibraryFile(JSON.parse(readFileSync(file, "utf8")));
  const events = library.titles.reduce((sum, title) => sum + title.watchEvents.length, 0);
  console.log(`OK: ${library.titles.length} titles, ${events} watch events accepted by ${resolve(web)}`);
} catch (error) {
  console.error(`REJECTED: ${error instanceof Error ? error.message : error}`);
  process.exit(1);
}
