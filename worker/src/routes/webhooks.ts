/**
 * Provider callbacks are intentionally disabled. The current dispatch pipeline
 * does not configure callback URLs and does not have provider- and tenant-bound
 * authentication or replay/ordering protection. Do not accept status changes
 * until those requirements are implemented and independently tested.
 */
export async function disabledStatusWebhook(): Promise<Response> {
  return new Response(JSON.stringify({
    error: {
      code: 'webhook_disabled',
      message: 'Provider status callbacks are not configured for this deployment',
    },
  }), { status: 503, headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' } });
}
