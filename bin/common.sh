#!/usr/bin/env bash

export_env_dir() {
  env_dir=$1
  whitelist_regex=${2:-''}
  blacklist_regex=${3:-'^(PATH|GIT_DIR|CPATH|CPPATH|LD_PRELOAD|LIBRARY_PATH|JAVA_OPTS)$'}
  if [ -d "$env_dir" ]; then
    for e in $(ls $env_dir); do
      echo "$e" | grep -E "$whitelist_regex" | grep -qvE "$blacklist_regex" &&
      export "$e=$(cat $env_dir/$e)"
      :
    done
  fi
}

get_play_version()
{
  local file=${1?"No file specified"}

  if [ ! -f $file ]; then
    return 0
  fi

  grep -P '.*-.*play[ \t]+[0-9\.]' ${file} | sed -E -e 's/[ \t]*-[ \t]*play[ \t]+([0-9A-Za-z\.]*).*/\1/'
}

check_compile_status()
{
  if [ "${PIPESTATUS[*]}" != "0 0" ]; then
    echo " !     Failed to build Play! application"
    rm -rf $CACHE_DIR/$PLAY_PATH
    echo " !     Cleared Play! framework from cache"
    exit 1
  fi
}

# SHA256 of play-<version>.zip from the official GitHub release, computed by us (GitHub shows none for old releases).
# To support another version: download the zip from
# https://github.com/playframework/play1/releases, check it, and add a line here.
play_sha256() {
  case "$1" in
    1.7.1) echo "deca2c18800ce3688ad328243bb937400ccf78a510fb18afe81d54a81086cb3e" ;;
  esac
}

validate_play_version() {
  local playVersion=${1}

  if [ "1.4.0" == "${playVersion}" ] || [ "1.3.2" == "${playVersion}" ]; then
    error "Unsupported version!
This version of Play! is incompatible with Linux. You may need to upgrade to a newer version.
For more information see this bug report:
https://play.lighthouseapp.com/projects/57987-play-framework/milestones/216577-141"
  elif [[ "${playVersion}" =~ ^2.* ]]; then
    error "Unsupported version!
Play 2.x requires the Scala buildpack. For more information see:
https://devcenter.heroku.com/articles/scala-support"
  fi
}

fail_play_install() {
  echo " !     $1"
  echo " !     Play! was not installed. Stopping the build."
  exit 1
}

# Installs Play! into $PLAY_PATH, only from the official GitHub release and only if the checksum matches.
install_play()
{
  local playVersion=$1
  local playZipFile="play-${playVersion}.zip"
  local playUrl="https://github.com/playframework/play1/releases/download/${playVersion}/${playZipFile}"
  local playSha256=$(play_sha256 "$playVersion")
  local tmpDir=$(mktemp -d)
  local playDir="${tmpDir}/play-${playVersion}"

  validate_play_version ${playVersion}

  echo "-----> Installing Play! ${playVersion}....."

  if [ -z "$playSha256" ]; then
    fail_play_install "No known checksum for Play! ${playVersion}. Add it to play_sha256 in bin/common.sh of the buildpack."
  fi

  echo "Downloading ${playUrl}" | indent
  curl --retry 3 --silent --show-error --fail --location "$playUrl" -o "${tmpDir}/${playZipFile}" ||
    fail_play_install "Could not download ${playUrl}"

  echo "${playSha256}  ${tmpDir}/${playZipFile}" | sha256sum -c --quiet - ||
    fail_play_install "Checksum mismatch for ${playZipFile}"
  echo "Checksum OK (sha256 ${playSha256})" | indent

  unzip -q "${tmpDir}/${playZipFile}" -d "$tmpDir" || fail_play_install "Could not unpack ${playZipFile}"

  # Keep only what is needed to build and run an app
  rm -rf $PLAY_PATH
  mkdir -p $PLAY_PATH/framework/src/play &&
  cp -r $playDir/framework/{dependencies.yml,lib,pym,templates} $playDir/framework/play-*.jar $PLAY_PATH/framework &&
  cp $playDir/framework/src/play/version $PLAY_PATH/framework/src/play &&
  cp -r $playDir/{modules,play,resources} $PLAY_PATH &&
  chmod +x $PLAY_PATH/play &&
  echo "$playSha256" > $PLAY_PATH/.zip-sha256 || fail_play_install "Could not copy Play! to $PLAY_PATH"

  rm -rf "$tmpDir"
  echo "Done installing Play!" | indent
}
