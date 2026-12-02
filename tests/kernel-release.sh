#!/usr/bin/env bash
set -euo pipefail

test_dir=$(mktemp -d)
trap 'rm -rf -- "$test_dir"' EXIT
export RELEASE_TEST_DIR=$test_dir RELEASE_TEST_GIT
RELEASE_TEST_GIT=$(command -v git)
export GITHUB_WORKSPACE=$PWD GITHUB_REPOSITORY=local/mock GITHUB_RUN_ID=1 GITHUB_SERVER_URL=https://github.com
export PATH="$test_dir/bin:$PATH"
mkdir "$test_dir"/{bin,artifacts,assets,source}
export RELEASE_TEST_REVISION RELEASE_TEST_TAG
RELEASE_TEST_REVISION=$(git rev-parse HEAD)
RELEASE_TEST_TAG="sheng-$(jq -r .version packages/kernel/source.json)-r1"

cat > "$test_dir/bin/git" <<'MOCK'
#!/usr/bin/env bash
if [[ "$1" == ls-remote ]]; then
  printf '%s\trefs/tags/%s\n' "$RELEASE_TEST_REVISION" "$RELEASE_TEST_TAG"
else
  exec "$RELEASE_TEST_GIT" "$@"
fi
MOCK
cat > "$test_dir/bin/gh" <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
root=$RELEASE_TEST_DIR
case "$1 $2" in
  'api --paginate')
    if [[ "$3" == */releases\?* ]]; then echo 42; exit 0; fi
    [[ "$3" == */releases/42/assets\?* ]]
    for asset in "$root/assets/"*; do
      [[ -f "$asset" ]] || continue
      name=${asset##*/}
      hash=$(sha256sum < "$asset" | cut -d' ' -f1)
      printf '%s\tsha256:%s\t%s\t%s\tuploaded\n' "$name" "$hash" "$(stat -c %s "$asset")" "$name"
    done
    ;;
  'api repos/local/mock/releases/42')
    if [[ -f "$root/published" ]]; then echo false; else echo true; fi ;;
  'api repos/local/mock/releases/assets/SHA256SUMS') cat "$root/assets/SHA256SUMS" ;;
  'run download')
    printf '%s\n' "$7" >> "$root/downloads"
    cp "$root/artifacts/$7/"* "$9/" ;;
  'api --method')
    case "$3" in
      POST)
        name=${4##*name=}
        printf '%s\n' "$name" >> "$root/uploads"
        cp "$8" "$root/assets/$name" ;;
      PATCH)
        [[ "$4" == repos/local/mock/releases/42 ]]
        if [[ -f "$root/fail-publish" ]]; then exit 1; fi
        touch "$root/published"
        echo "$RELEASE_TEST_TAG" ;;
      *) exit 1 ;;
    esac ;;
  *) exit 1 ;;
esac
MOCK
chmod +x "$test_dir/bin/"*
source_dir=$test_dir/source
cp flake.lock "$source_dir/"
printf '%s\n' "$RELEASE_TEST_REVISION" > "$source_dir/revision.txt"
printf 'sample image\n' > "$source_dir/image"
(
  cd "$source_dir"
  sha256sum revision.txt flake.lock image > SHA256SUMS
)
bash scripts/pack-release-archive "$source_dir" "$test_dir/artifacts/release-sheng-kernel-closure" sheng-kernel-closure.zip
bash scripts/pack-release-archive "$source_dir" "$test_dir/repack" sheng-kernel-closure.zip
cmp "$test_dir/repack/sheng-kernel-closure.zip" "$test_dir/artifacts/release-sheng-kernel-closure/sheng-kernel-closure.zip"
printf 'corrupt\n' >> "$source_dir/image"
if bash scripts/pack-release-archive "$source_dir" "$test_dir/corrupt" sheng-kernel-closure.zip; then exit 1; fi
printf 'sample image\n' > "$source_dir/image"
rm "$source_dir/revision.txt"
for root in userdata linux; do
  for image in tty kde gnome; do
    for boot in efi extlinux; do
      printf 'revision=%s\nboot=%s\nroot_partlabel=%s\nimage=%s\n' \
        "$RELEASE_TEST_REVISION" "$boot" "$root" "$image" > "$source_dir/manifest.txt"
      (cd "$source_dir" && sha256sum manifest.txt flake.lock image > SHA256SUMS)
      name="flash-$boot-$root-$image"
      bash scripts/pack-release-archive "$source_dir" "$test_dir/artifacts/release-$name" "$name.zip"
    done
    sed -i 's/^boot=extlinux$/boot=efi/' "$source_dir/manifest.txt"
    (cd "$source_dir" && sha256sum manifest.txt flake.lock image > SHA256SUMS)
    name="closure-$root-$image"
    bash scripts/pack-release-archive "$source_dir" "$test_dir/artifacts/release-$name" "$name.zip"
  done
done

touch "$test_dir/fail-publish"
if bash scripts/publish-kernel-release; then exit 1; fi
test "$(wc -l < "$test_dir/uploads")" -eq 20
test ! -e "$test_dir/published"

# Leave the manifest in place and drop an asset to exercise selective re-upload.
missing=flash-efi-linux-tty.zip
rm "$test_dir/assets/$missing"
: > "$test_dir/uploads"
if bash scripts/publish-kernel-release; then exit 1; fi
test "$(cat "$test_dir/uploads")" = "$missing"

# An intact draft only downloads the checksum manifest, with no artifact traffic.
rm "$test_dir/fail-publish"
: > "$test_dir/uploads"
: > "$test_dir/downloads"
bash scripts/publish-kernel-release
test -f "$test_dir/published"
test ! -s "$test_dir/uploads"
test ! -s "$test_dir/downloads"
bash scripts/publish-kernel-release
