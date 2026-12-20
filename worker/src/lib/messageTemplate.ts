/** Render the single supported composer variable exactly once.
 * Names are literal text, never replacement-pattern strings or templates. */
export function hasNameVariable(body: string): boolean {
  return /\{\{\s*name\s*\}\}/i.test(body);
}

export function renderNameVariable(body: string, name?: string | null): string {
  if (!hasNameVariable(body)) return body;
  const value = name?.trim();
  if (!value) throw new Error('A recipient name is required when using {{name}}');
  return body.replace(/\{\{\s*name\s*\}\}/gi, () => value);
}
