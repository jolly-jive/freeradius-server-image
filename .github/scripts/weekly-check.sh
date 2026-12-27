#!/bin/bash
#
#  Weekly check: is the published image for build.env out of date?
#
#  Looks at three things and writes a Markdown report:
#    1. how far upstream master has moved past UPSTREAM_REF;
#    2. whether the image was built on the current base image;
#    3. which security updates the image lacks, and whether a rebuild
#       would pick each of them up.
#
#  A rebuild does not upgrade packages that are already in the base
#  image (the upstream Dockerfile runs no apt-get upgrade in its final
#  stage), so a missing update counts as fixable only when the package
#  is not in the base image, or the base image already has the update.
#
#  Needs docker, curl, jq and git.  Run from the repository root.
#  Writes the report to $REPORT (default: report.md) and, under GitHub
#  Actions, sets the step output "action" to yes or no.
#
set -euo pipefail

IMAGE=${IMAGE:-cayenneryo/freeradius-server}
UPSTREAM_REPO=${UPSTREAM_REPO:-FreeRADIUS/freeradius-server}
UPSTREAM_BRANCH=${UPSTREAM_BRANCH:-master}
UPSTREAM_THRESHOLD=${UPSTREAM_THRESHOLD:-200}
REPORT=${REPORT:-report.md}

. ./build.env

short=$(printf '%s' "$UPSTREAM_REF" | cut -c1-7)
suffix="-devel-${DIST}-${short}-r${BUILD}"
reasons=()
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

curl_gh() {
	if [ -n "${GH_TOKEN:-}" ]; then
		curl -fsSL -H "Authorization: Bearer $GH_TOKEN" "$@"
	else
		curl -fsSL "$@"
	fi
}

#
#  The tag published for build.env.  The version part comes from the
#  upstream tree, so match on the rest of the tag.
#
tag=$(curl -fsSL "https://hub.docker.com/v2/repositories/$IMAGE/tags?page_size=100&name=$suffix" |
	jq -r --arg s "$suffix" '.results[].name | select(test("^[0-9]+\\.[0-9]+\\.[0-9]+" + $s + "$"))' |
	head -n 1)

#
#  Upstream.
#
upstream_head=$(git ls-remote "https://github.com/$UPSTREAM_REPO" "refs/heads/$UPSTREAM_BRANCH" | cut -f1)
compare=$(curl_gh "https://api.github.com/repos/$UPSTREAM_REPO/compare/$UPSTREAM_REF...$upstream_head")
ahead=$(jq -r .ahead_by <<<"$compare")
head_date=$(curl_gh "https://api.github.com/repos/$UPSTREAM_REPO/commits/$upstream_head" | jq -r '.commit.committer.date // empty' | cut -c1-10)
if [ "$ahead" -ge "$UPSTREAM_THRESHOLD" ]; then
	reasons+=("Upstream $UPSTREAM_BRANCH is $ahead commits ahead of UPSTREAM_REF (threshold $UPSTREAM_THRESHOLD).")
fi

#
#  The base image named in the upstream Dockerfile (ARG from=...).
#
base=$(curl -fsSL "https://raw.githubusercontent.com/$UPSTREAM_REPO/$UPSTREAM_REF/scripts/docker/build/$DIST/Dockerfile.service" |
	sed -n 's/^ARG from=//p' | head -n 1)
base=${base:-ubuntu:26.04}
docker pull -q "$base" > /dev/null

pebble_go() {
	docker run --rm --entrypoint sh "$1" -c \
		'if [ -e /usr/bin/pebble ]; then grep -aoE "go1\.[0-9]+\.[0-9]+" /usr/bin/pebble | sort -u | tr "\n" " "; else echo none; fi'
}

{
	echo "# Weekly check of $IMAGE"
	echo
	echo "Checked $(date -u '+%Y-%m-%d %H:%M UTC') on $(uname -m)."
	echo
} > "$work/head.md"

if [ -z "$tag" ]; then
	reasons+=("No image is published for build.env (*$suffix). Run Build and push.")
	{
		echo "## build.env"
		echo
		echo "- UPSTREAM_REF: \`$short\`, BUILD: $BUILD"
		echo "- Published tag: none"
		echo
	} > "$work/body.md"
else
	ref="$IMAGE:$tag"
	docker pull -q "$ref" > /dev/null
	published=$(curl -fsSL "https://hub.docker.com/v2/repositories/$IMAGE/tags/$tag" | jq -r .last_updated | cut -c1-10)

	#  The image was built on the current base if the base's layers are
	#  the first layers of the image.
	img_layers=$(docker image inspect -f '{{json .RootFS.Layers}}' "$ref")
	base_layers=$(docker image inspect -f '{{json .RootFS.Layers}}' "$base")
	if jq -e --argjson b "$base_layers" '.[0:($b | length)] == $b' <<<"$img_layers" > /dev/null; then
		base_current="yes"
	else
		base_current="no (the base image has been updated since)"
	fi

	#  Security updates the image lacks: package, installed, available.
	docker run --rm --entrypoint sh "$ref" -c \
		'apt-get update -qq > /dev/null 2>&1; apt list --upgradable 2> /dev/null' |
		grep -- '-security' |
		sed -E 's#^([^/]+)/[^ ]+ ([^ ]+) [^ ]+ \[upgradable from: ([^]]+)\]$#\1 \3 \2#' > "$work/security.txt" || true

	#  Classify each against the current base image.
	docker run --rm -i "$base" sh -c '
		while read -r p old new; do
			b=$(dpkg-query -W -f "\${db:Status-Abbrev}|\${Version}" "$p" 2> /dev/null || true)
			case "$b" in
			ii*)	bv=${b#*|}
				if dpkg --compare-versions "$bv" ge "$new"; then
					echo "rebuild $p $old $new base:$bv"
				else
					echo "wait $p $old $new base:$bv"
				fi ;;
			*)	echo "rebuild $p $old $new not-in-base" ;;
			esac
		done' < "$work/security.txt" > "$work/classified.txt"

	fixable=$(grep -c '^rebuild ' "$work/classified.txt" || true)
	waiting=$(grep -c '^wait ' "$work/classified.txt" || true)
	if [ "$fixable" -gt 0 ]; then
		reasons+=("$fixable package(s) with security updates would be updated by a rebuild (raise BUILD).")
	fi

	img_pebble=$(pebble_go "$ref")
	base_pebble=$(pebble_go "$base")

	{
		echo "## Published image"
		echo
		echo "- Tag: \`$tag\` (published $published)"
		echo "- Built on the current \`$base\`: $base_current"
		echo "- Go in \`/usr/bin/pebble\`: image ${img_pebble% }, current base ${base_pebble% }"
		echo
		echo "## Security updates missing from the image"
		echo
		echo "- Fixed by a rebuild: $fixable"
		echo "- Waiting for a base image update: $waiting"
		echo
		if [ -s "$work/classified.txt" ]; then
			echo "| Package | In image | Available | Base image | A rebuild |"
			echo "| --- | --- | --- | --- | --- |"
			sort -k1,1 -k2,2 "$work/classified.txt" | while read -r kind p old new where; do
				case "$where" in
				base:*)	where=${where#base:} ;;
				*)	where="not in base" ;;
				esac
				if [ "$kind" = rebuild ]; then kind="updates it"; else kind="does not"; fi
				echo "| $p | $old | $new | $where | $kind |"
			done
			echo
		fi
	} > "$work/body.md"
fi

{
	echo "## Upstream"
	echo
	echo "- build.env: \`$short\` (BUILD=$BUILD)"
	echo "- $UPSTREAM_BRANCH: \`$(printf '%s' "$upstream_head" | cut -c1-7)\`${head_date:+ ($head_date)}, $ahead commits ahead"
	echo
} >> "$work/body.md"

{
	cat "$work/head.md"
	if [ ${#reasons[@]} -gt 0 ]; then
		echo "**Action suggested: yes**"
		echo
		for r in "${reasons[@]}"; do echo "- $r"; done
	else
		echo "**Action suggested: no**"
	fi
	echo
	cat "$work/body.md"
} > "$REPORT"

if [ -n "${GITHUB_OUTPUT:-}" ]; then
	if [ ${#reasons[@]} -gt 0 ]; then echo "action=yes"; else echo "action=no"; fi >> "$GITHUB_OUTPUT"
fi
