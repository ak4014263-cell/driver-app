import fs from "fs";
import path from "path";
import dotenv from "dotenv";

/**
 * Load local env for scripts / emulator.
 * Prefer `.env.local` (not deployed by Firebase) over `.env`.
 * Never logs secret values.
 */
export function loadLocalEnv(): void {
  const roots = [
    process.cwd(),
    path.resolve(process.cwd(), "functions"),
    path.resolve(__dirname, "../.."),
  ];

  // Later files do not override earlier ones when using dotenv default.
  // Load `.env` first, then `.env.local` with override so local secrets win.
  for (const root of roots) {
    const envPath = path.join(root, ".env");
    const localPath = path.join(root, ".env.local");
    let loaded = false;
    if (fs.existsSync(envPath)) {
      dotenv.config({path: envPath});
      loaded = true;
    }
    if (fs.existsSync(localPath)) {
      dotenv.config({path: localPath, override: true});
      loaded = true;
    }
    if (loaded) {
      return;
    }
  }
}
