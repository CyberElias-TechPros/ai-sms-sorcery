/** User-managed phone suppression and a history of changes. */
import { Env } from '../lib/env';
import { AuthContext } from '../lib/auth';
import { json, readJson, nowIso, badRequest } from '../lib/http';
import { asEnum, asPhone, asString } from '../lib/validate';
import { uuid } from '../lib/crypto';

export async function setSuppression(env: Env, userId: string, phone: string, action: 'suppress' | 'restore', note: string): Promise<void> {
  const now = nowIso();
  if (action === 'suppress') {
    await env.DB.batch([
      env.DB.prepare(`INSERT INTO suppression_events (id,user_id,phone_number,action,note,created_at)
        SELECT ?,?,?, 'suppressed',?,? WHERE NOT EXISTS
        (SELECT 1 FROM suppressions WHERE user_id=? AND phone_number=?)`)
        .bind(uuid(), userId, phone, note, now, userId, phone),
      env.DB.prepare('INSERT OR IGNORE INTO suppressions (user_id,phone_number,created_at) VALUES (?,?,?)')
        .bind(userId, phone, now),
    ]);
  } else {
    await env.DB.batch([
      env.DB.prepare(`INSERT INTO suppression_events (id,user_id,phone_number,action,note,created_at)
        SELECT ?,?,?, 'restored',?,? WHERE EXISTS
        (SELECT 1 FROM suppressions WHERE user_id=? AND phone_number=?)`)
        .bind(uuid(), userId, phone, note, now, userId, phone),
      env.DB.prepare('DELETE FROM suppressions WHERE user_id=? AND phone_number=?').bind(userId, phone),
    ]);
  }
}

export async function listSuppressions(ctx: AuthContext, env: Env, request: Request): Promise<Response> {
  const url = new URL(request.url);
  const page = Math.max(1, Math.floor(Number(url.searchParams.get('page')) || 1));
  const pageSize = Math.min(100, Math.max(1, Math.floor(Number(url.searchParams.get('pageSize')) || 25)));
  const count = await env.DB.prepare('SELECT COUNT(*) AS n FROM suppressions WHERE user_id=?').bind(ctx.user.id).first<{ n: number }>();
  const rows = await env.DB.prepare('SELECT phone_number, created_at FROM suppressions WHERE user_id=? ORDER BY created_at DESC, phone_number LIMIT ? OFFSET ?')
    .bind(ctx.user.id, pageSize, (page - 1) * pageSize).all<{ phone_number: string; created_at: string }>();
  return json({ items: rows.results.map((r) => ({ phoneNumber: r.phone_number, createdAt: r.created_at })), total: count?.n ?? 0, page, pageSize });
}

export async function changeSuppression(ctx: AuthContext, env: Env, request: Request): Promise<Response> {
  const body = await readJson(request);
  const phone = asPhone(body.phoneNumber);
  const action = asEnum(body.action, ['suppress', 'restore'] as const, 'action');
  if (action === 'restore' && body.confirmed !== true) throw badRequest('Confirm that you have reviewed the recipient’s permission before restoring');
  const note = action === 'restore'
    ? asString(body.note, 'note', { min: 5, max: 500 })
    : body.note ? asString(body.note, 'note', { max: 500 }) : 'Manual opt-out';
  await setSuppression(env, ctx.user.id, phone, action, note);
  return json({ phoneNumber: phone, suppressed: action === 'suppress' });
}
