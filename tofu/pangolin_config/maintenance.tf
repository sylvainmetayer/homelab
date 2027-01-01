# ---------------------------------------------------------------------------
# Maintenance page: off, since 2027-01-01 (Sylvain's choice).
#
# Since 1.29, Pangolin serves its own error page when an app does not answer:
# it says which hop failed (visitor, Pangolin, app) and keeps the real status
# (502, 503, 504), in HTML, JSON or plain text depending on the client
# (server/lib/traefik/errorPages.ts). The automatic maintenance page sat in
# front of it (router priority 2000) and answered 200 with a generic text, so
# it is switched off on every resource.
#
# The `maintenance_*` attributes stay declared: they are optional+computed, the
# same shape that left hc_scheme NULL on gramps and scanopy and cost two
# outages, and a page switched back on in the UI must show in a plan. `type`
# stays `automatic`: `forced` would black out a healthy site.
# `maintenance_estimated_time` is left undeclared: display-only, and an
# optional+computed attribute cannot be pinned to null.
#
# Healthchecks: a dead app answers 502, 503 or 504, outside the accepted codes
# of its monitor, hence DOWN. The monitors also keep the inverted keyword on
# the title (`uptimekuma_monitor_http_keyword.healthcheck`, websites.tf): the
# maintenance page answers 200, so one switched on by hand in the UI would
# otherwise pass for a healthy app. The title must appear nowhere in a healthy
# app's landing page.
# ---------------------------------------------------------------------------

locals {
  maintenance = {
    enabled = false
    type    = "automatic"
    title   = "Service temporairement indisponible"
    message = "Ce service est momentanément hors ligne. Il redeviendra accessible dès que possible."
  }
}
