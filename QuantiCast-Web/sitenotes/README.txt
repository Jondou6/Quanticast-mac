QuantiClip for quantisheet.com
==============================

1. Copy the quanticlip folder to the site, so the page is at https://quantisheet.com/quanticlip/
   It is five small files plus a font licence. It needs no build step, server code, keys or accounts.

2. The site's normal policy will break it: recordings play from blob: addresses. In the site's _worker.js, for
   every path that starts with /quanticlip/, send these two headers in place of the site's own. Use the text in the
   files word for word:
     Content-Security-Policy   quanticlip-csp.txt
     Permissions-Policy        quanticlip-permissions-policy.txt
   Start from the worker that is live now and keep its /app/ policy. cloudflare/site/README.md explains why, and has
   the check to run before any worker deploy.

3. Check it live, in Chrome on a computer: record one minute of a tab with sound and the microphone, stop, play, trim
   and save. Then take one screenshot. If Record does nothing or the video stays black, look at the two headers first.

The page sends nothing anywhere. Recordings stay in the visitor's browser until they save or delete them.
