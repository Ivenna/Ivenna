# Docker deployment example

`Containerfile.kernel` pins the release with `IVENNA_VERSION` (default `v0.1.1`).
That pin is deliberate: deployments should be reproducible, so bump it by hand
after a release rather than tracking `latest`.

Three services, three volumes, one compose network:

| Service | Image | Published port |
|---|---|---|
| `kernel` | built from the release tarball (`Containerfile.kernel`) | `127.0.0.1:8090` |
| `mail` | `stalwartlabs/stalwart:v1.0.2` | none |
| `memory` | built from `apps/memory/Containerfile` | none |

The kernel reaches mail over HTTP (`MAIL_SESSION_URL=http://mail:8080/jmap/session`)
and memory over SSH (`MEMORY_SSH_TARGET=ivenna-memory`, forced command
`memory-shell`). Neither service is reachable from outside the compose network.

## First run

```sh
./setup.sh
docker compose up -d
```

`setup.sh` writes `.env` from `.env.example`, generates the client and host SSH
keys, pins the host key in `keys/memory/known_hosts`, and applies the mail plan
through Stalwart's recovery mode. Re-running it keeps existing files.

Set `LLM_API_KEY` in `.env` before starting the kernel.

## Checks

```sh
# kernel is ready
curl --fail http://127.0.0.1:8090/readyz

# arbitrary command refused: exit 2, "Input type not supported."
docker compose exec -T kernel ssh -F /keys/memory/config ivenna-memory ls </dev/null

# forwarding refused: exit 255, "administratively prohibited"
docker compose exec -T kernel ssh -F /keys/memory/config -W memory:22 ivenna-memory
```

Both are supposed to fail. If either succeeds, the deployment does not match
the documented constraints.

Do **not** use `ssh -N -L` as the forwarding check: a refused forward does not
make that client exit, so it hangs instead of failing (exit 124 under `timeout`),
which in a script looks like success. Verified against `localhost/ivenna-memory`
with `memory-shell` as the forced command.

## Teardown

```sh
docker compose down -v    # also removes the three volumes
```
