"""Pin executable scripts in the trusted static build, before any edge transforms."""

from base64 import b64encode
from hashlib import sha256
from html import escape
from html.parser import HTMLParser
from pathlib import Path


class Page(HTMLParser):
    def __init__(self):
        super().__init__()
        self.head = None
        self.executable = False
        self.hashes = set()

    def handle_starttag(self, tag, attributes):
        attrs = dict(attributes)
        if tag == "head" and self.head is None:
            line, column = self.getpos()
            self.head = (line - 1, column + len(self.get_starttag_text()))
        if any(key.startswith("on") for key in attrs):
            raise ValueError("Move inline event handlers into a script")
        if tag == "script":
            self.executable = "src" not in attrs and attrs.get("type") not in (
                "application/ld+json", "application/json",
            )

    def handle_endtag(self, tag):
        if tag == "script":
            self.executable = False

    def handle_data(self, text):
        if self.executable and text.strip():
            digest = b64encode(sha256(text.encode()).digest()).decode()
            self.hashes.add(f"'sha256-{digest}'")


def build():
    dist = Path("dist")
    headers_path = dist / "_headers"
    headers = headers_path.read_text()
    csp_line, = (s for s in headers.splitlines() if s.startswith("  Content-Security-Policy:"))
    directive, = (s.strip() for s in csp_line.split(";") if s.strip().startswith("script-src "))
    if "'unsafe-inline'" not in directive:
        raise ValueError("Expected script source template in public/_headers")

    site_hashes = set()
    for path in sorted(dist.rglob("*.html")):
        page = Page()
        html = path.read_text()
        try:
            page.feed(html)
            page.close()
        except ValueError as error:
            raise ValueError(f"{path}: {error}") from error
        if page.head is None:
            if page.hashes:
                raise ValueError(f"{path}: executable script without head")
            continue
        # A Pages Function can return this document without the static asset
        # headers. Enforce the page's own hashes before any script in its head.
        line, column = page.head
        offset = sum(map(len, html.splitlines(keepends=True)[:line])) + column
        page_policy = directive.replace("'unsafe-inline'", " ".join(sorted(page.hashes))).strip()
        meta = f'<meta http-equiv="Content-Security-Policy" content="{escape(page_policy, quote=True)}">'
        path.write_text(html[:offset] + meta + html[offset:])
        site_hashes.update(page.hashes)

    if not site_hashes:
        raise ValueError("No executable inline scripts found; check the build directory")
    final = csp_line.replace(directive, directive.replace("'unsafe-inline'", " ".join(sorted(site_hashes))))
    if len(final.encode()) > 2000:
        raise ValueError("Cloudflare Pages _headers line exceeds 2000 bytes; externalize scripts")
    headers_path.write_text(headers.replace(csp_line, final))


if __name__ == "__main__":
    build()
