# Sourced before xcodebuild. Xcode writes the build environment into its build data, so
# credentials exported in the shell are dropped first. scripts/verification/cleanenv.py
# applies the same rule to the verification runner.
for name in $(compgen -e); do
  case "$(printf '%s' "$name" | tr '[:lower:]' '[:upper:]')" in
    *TOKEN*|*SECRET*|*PASSWORD*|*PASSWD*|*CREDENTIAL*|*API_KEY*|*APIKEY*|*_KEY|*_PAT)
      unset "$name" ;;
  esac
done
unset name
