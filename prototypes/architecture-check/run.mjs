// Runs a test file and prints only the error message on failure (PGlite errors carry the whole SQL text).
const file = process.argv[2];
process.on('unhandledRejection', (e) => { console.error('FAILED:', e?.message, e?.detail || '', e?.where || ''); process.exit(1); });
try { await import(new URL(file, import.meta.url)); } catch (e) { console.error('FAILED:', e?.message, e?.detail || '', e?.where || ''); process.exit(1); }
