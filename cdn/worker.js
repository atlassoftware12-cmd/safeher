// Serves the download site and APKs (from ./public), and keeps the SafeHer API awake.
//
// Render's free plan puts the API to sleep after 15 minutes without traffic, and the
// next request then waits 30-60 s while it starts: an SOS or sign-in feels frozen.
// A ping every 10 minutes keeps it running (one free service fits Render's 750 h/month).
const API_HEALTH = "https://safeher-api-ut5l.onrender.com/health";

export default {
  // Static files are served by the assets binding before this runs; anything else 404s.
  async fetch(request, env) {
    return env.ASSETS.fetch(request);
  },

  async scheduled(_event, _env, ctx) {
    ctx.waitUntil(fetch(API_HEALTH, { headers: { "User-Agent": "safeher-keepwarm" } }));
  },
};
