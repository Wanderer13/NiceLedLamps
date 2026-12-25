"""Uploads the Play bundle to a Google Play track.

    pip install google-auth requests
    python tool/publish_play.py --key C:/path/outside/the/repo/service-account.json

By default this only checks the upload with Google and changes nothing. Add
--commit to publish it to the track. The first bundle of a new app has to be
uploaded by hand in Play Console.
"""
import argparse
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BUNDLE = os.path.join(
    ROOT, "build", "app", "outputs", "bundle", "playRelease", "app-play-release.aab"
)
NOTES = os.path.join(ROOT, "store", "en-US", "release_notes.txt")
PACKAGE = "com.niceledlamps"
HOST = "https://androidpublisher.googleapis.com"
API = f"{HOST}/androidpublisher/v3/applications/{PACKAGE}/edits"
UPLOAD = f"{HOST}/upload/androidpublisher/v3/applications/{PACKAGE}/edits"
SCOPE = "https://www.googleapis.com/auth/androidpublisher"


def parse_args():
    parser = argparse.ArgumentParser(description="Upload the Play bundle to Google Play.")
    parser.add_argument(
        "--key",
        default=os.environ.get("PLAY_SERVICE_ACCOUNT"),
        help="service account JSON file, or set PLAY_SERVICE_ACCOUNT",
    )
    parser.add_argument("--aab", default=BUNDLE)
    parser.add_argument(
        "--track",
        default="internal",
        help="internal, alpha (closed testing), beta (open testing), production, "
        "or the name of your own closed track",
    )
    parser.add_argument(
        "--draft", action="store_true", help="leave the release as a draft in Play Console"
    )
    parser.add_argument("--commit", action="store_true", help="publish instead of only checking")
    return parser.parse_args()


def call(session, method, url, **kwargs):
    response = session.request(method, url, timeout=600, **kwargs)
    if response.ok:
        return response.json() if response.content else {}
    try:
        message = response.json()["error"]["message"]
    except (ValueError, KeyError, TypeError):
        message = response.text[:500]
    sys.exit(f"Google Play answered {response.status_code}: {message}")


def main():
    args = parse_args()
    if not args.key or not os.path.isfile(args.key):
        sys.exit("Give the service account file with --key.")
    if os.path.abspath(args.key).lower().startswith(ROOT.lower() + os.sep):
        sys.exit("Move the service account file out of the project, which is public on GitHub.")
    if not os.path.isfile(args.aab):
        sys.exit(f"No bundle at {args.aab}. Build it first, see docs/build.md.")
    with open(NOTES, encoding="utf-8") as file:
        notes = file.read().strip()
    if len(notes) > 500:
        sys.exit(f"Release notes have {len(notes)} characters. Google Play allows 500.")

    from google.auth.transport.requests import AuthorizedSession
    from google.oauth2 import service_account

    credentials = service_account.Credentials.from_service_account_file(args.key, scopes=[SCOPE])
    session = AuthorizedSession(credentials)

    edit = call(session, "POST", API, json={})["id"]
    with open(args.aab, "rb") as bundle:
        uploaded = call(
            session,
            "POST",
            f"{UPLOAD}/{edit}/bundles",
            params={"uploadType": "media"},
            headers={"Content-Type": "application/octet-stream"},
            data=bundle,
        )
    code = uploaded["versionCode"]
    print(f"Uploaded version code {code}.")
    call(
        session,
        "PUT",
        f"{API}/{edit}/tracks/{args.track}",
        json={
            "track": args.track,
            "releases": [
                {
                    "versionCodes": [str(code)],
                    "status": "draft" if args.draft else "completed",
                    "releaseNotes": [{"language": "en-US", "text": notes}],
                }
            ],
        },
    )
    if args.commit:
        call(session, "POST", f"{API}/{edit}:commit")
        print(f"Released version code {code} to {args.track}.")
    else:
        call(session, "POST", f"{API}/{edit}:validate")
        call(session, "DELETE", f"{API}/{edit}")
        print("Google accepts this release. Nothing was published. Add --commit to publish it.")


if __name__ == "__main__":
    main()
