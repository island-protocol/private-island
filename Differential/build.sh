#!/bin/sh
# Compiles Cases.hs against the core of private island, the implementation in
# Haskell: build.sh <output> [<flake>]. The flake is private island at the
# revision last compared with, unless another is named, such as a checkout.
set -eu
flake=${2:-github:island-protocol/private-island/7f821cac6868af3e59e93bea4e21fe1c24e8bf8c}
here=$(cd "$(dirname "$0")" && pwd)
core=$(nix build --no-link --print-out-paths "$flake#island-core")
ghc=$(nix-store -qR "$core" | grep -E -- '-ghc-9[0-9.]*$' | head -1)
work=$(mktemp -d)
mkdir "$work/packages"
for path in $(nix-store -qR "$core"); do
  if [ "$path" != "$ghc" ]; then
    find "$path"/lib/ghc-*/lib/package.conf.d -name '*.conf' -exec cp -f {} "$work/packages" \; 2>/dev/null || true
  fi
done
"$ghc/bin/ghc-pkg" recache --package-db "$work/packages"
nice "$ghc/bin/ghc" -v0 -j1 -XGHC2021 -XLambdaCase -XOverloadedStrings -XOverloadedRecordDot \
  -XDuplicateRecordFields -XNoFieldSelectors -XNamedFieldPuns -package-db "$work/packages" \
  -outputdir "$work" -o "$1" "$here/Cases.hs"
