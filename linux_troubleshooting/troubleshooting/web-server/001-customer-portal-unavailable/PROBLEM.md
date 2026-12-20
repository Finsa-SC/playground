# Incident: Customer Portal Unavailable

The customer portal is currently unavailable.

The web server host is reachable, but requests to the portal do not return the expected website. The web server service may appear healthy, so do not assume that a running service means the deployment is functioning correctly.

## Expected result after remediation

- The web server starts successfully and remains enabled at boot.
- The customer portal responds over HTTP on port 80.
- A request to `http://localhost/` returns HTTP status `200`.
- The response contains the heading `Customer Portal`.
- The deployed release is served from the intended active deployment.
- The fix survives a web server service restart.

The incident is considered resolved only when the expected website is served successfully, not merely when the web server process is running.
