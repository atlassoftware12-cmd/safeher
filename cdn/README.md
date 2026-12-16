# Download mirror

`https://safeher.atlassoftware12.workers.dev` serves the download page from `docs/`
and the APKs of the latest release, so phones download from Cloudflare instead of
GitHub's slow release file server.

The release workflow builds `public/` and deploys it on every `v*` tag. By hand:

```sh
rm -rf cdn/public && cp -R docs cdn/public && mkdir cdn/public/download
cp SafeHer-arm64.apk SafeHer-arm32.apk SHA256SUMS.txt cdn/public/download/
cd cdn && npx wrangler deploy
```

`public/` is not committed.
