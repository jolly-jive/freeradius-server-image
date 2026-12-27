# FreeRADIUS v4 (unofficial, development branch)

> **This is not an official FreeRADIUS image.** It is an unofficial build of the FreeRADIUS v4 development branch, made by an individual. It is not affiliated with, endorsed by, or supported by the FreeRADIUS project or NetworkRADIUS.

FreeRADIUS v4 has not been released. These images are developer builds of a pre-release branch: they carry no stability, compatibility, or security guarantees, and are **not recommended for production use**. Test them in your own environment before relying on them.

- Architectures: `linux/amd64`, `linux/arm64`
- Base image: `ubuntu:26.04`
- Source: [FreeRADIUS/freeradius-server](https://github.com/FreeRADIUS/freeradius-server), built with the Dockerfile in the upstream tree (`scripts/docker/build/ubuntu26/Dockerfile.service`), unmodified
- Build repository: [jolly-jive/freeradius-server-image](https://github.com/jolly-jive/freeradius-server-image)

## Tags

```
4.0.41575-devel-ubuntu26-3af4e9e-r2
│         │     │        │       └ build number (rebuilds of the same commit)
│         │     │        └ upstream commit (first 7 hex digits)
│         │     └ base distribution
│         └ developer build
└ version, as printed by `freeradius -v`
```

- The third number of the version counts the commits since the upstream tag `branch_4_0_0`, so a larger number is a newer commit.
- A rebuild of the same commit picks up newer base image and Ubuntu packages, and gets a higher build number.
- A published tag is never overwritten. Pin the tag you use.
- There is no moving tag. `latest` and tags that start with `4.0.0-devel-` are from an earlier naming scheme and are not updated: do not use them.

The full upstream commit is in the `org.opencontainers.image.revision` label:

```sh
docker inspect --format '{{ index .Config.Labels "org.opencontainers.image.revision" }}' cayenneryo/freeradius-server:<tag>
```

## Usage

The server binary is `freeradius`, and the configuration is in `/etc/freeradius` (also reachable as `/etc/raddb`). The entrypoint passes arguments that start with `-` to `freeradius -f`, and accepts `radiusd` as an alias for `freeradius`. The container starts as root; the server then switches to the `freerad` user (uid 101, gid 101).

```sh
# Show the version
docker run --rm cayenneryo/freeradius-server:<tag> -v

# Check the configuration
docker run --rm cayenneryo/freeradius-server:<tag> -XC

# Run in debug mode
docker run --rm -p 1812:1812/udp -p 1813:1813/udp cayenneryo/freeradius-server:<tag> -X
```

To use your own configuration, mount it over `/etc/freeradius`, or build an image on top of this one. The files must be readable by the `freerad` user.

## Security scanner reports

Vulnerability scanners may report Go standard library issues in `/usr/bin/pebble`. That file comes from the `ubuntu:26.04` base image; it is not used or run in this image. It goes away when Ubuntu rebuilds it and the image is rebuilt on the new base.

## No warranty

THIS IMAGE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. In no event shall the author be liable for any claim, damages, or other liability arising from, out of, or in connection with the use of this image, including (without limitation) data loss, service outages, or security incidents.

## License

FreeRADIUS is licensed under the GNU General Public License, version 2 or later; see the upstream [LICENSE](https://github.com/FreeRADIUS/freeradius-server/blob/master/LICENSE). The source of each image is the upstream commit named in its tag and its `org.opencontainers.image.revision` label.

The build files in [jolly-jive/freeradius-server-image](https://github.com/jolly-jive/freeradius-server-image) are licensed under the Apache License 2.0.
