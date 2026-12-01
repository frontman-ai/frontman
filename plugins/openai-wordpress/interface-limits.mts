export function interfaceLimitErrors(ui: Record<string, unknown>): string[] {
  const errors: string[] = [];
  for (const [field, max] of [["displayName", 30], ["shortDescription", 30], ["longDescription", 4000]] as const) {
    const value = ui[field];
    if (typeof value !== "string" || value.length > max) errors.push(`interface.${field}: expected a string of at most ${max} characters.`);
  }
  for (const [field, count, length] of [["defaultPrompt", 3, 128], ["capabilities", 20, 120]] as const) {
    const values = ui[field];
    if (!Array.isArray(values) || values.length > count ||
        values.some((value: unknown) => typeof value !== "string" || value.length > length)) {
      errors.push(`interface.${field}: expected at most ${count} strings of at most ${length} characters each.`);
    }
  }
  return errors;
}
