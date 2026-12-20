# Web Server Troubleshooting: Customer Portal Deployment

## Incident Overview

The Customer Portal was returning an HTTP `404 Not Found` response even though the web server appeared to be running.

The objective was to identify the root cause without making unnecessary changes to the existing configuration.

## Troubleshooting Process

### 1. Check Listening Ports

First, I inspected the listening ports to determine whether the HTTP service was accepting connections.

```bash
ss -tulpn
```

I found that port `80` was listening on both IPv4 and IPv6.

Based on this result, I decided to test the HTTP response directly instead of immediately investigating the service status.

### 2. Test the HTTP Response

I sent an HTTP request to the local web server.

```bash
curl http://localhost:80
```

The server returned:

```http
HTTP/1.1 404 Not Found
```

The response also identified the web server as:

```text
nginx/1.28.3 (Ubuntu)
```

This indicated that the HTTP request was reaching Nginx, but the requested resource was not being served successfully.

### 3. Inspect the Nginx Configuration

Next, I inspected the Nginx configuration directory.

```bash
ls /etc/nginx/
```

I checked the main configuration file:

```bash
sudo cat /etc/nginx/nginx.conf
```

I found that Nginx loaded virtual host configurations from:

```nginx
include /etc/nginx/conf.d/*.conf;
include /etc/nginx/sites-enabled/*;
```

I also checked `conf.d` and found no additional configuration files.

### 4. Identify the Active Virtual Host

I inspected the enabled and available virtual hosts.

```bash
sudo ls -la /etc/nginx/sites-enabled/
sudo ls -la /etc/nginx/sites-available/
```

There was only one enabled virtual host:

```text
customer-portal
```

I inspected its configuration:

```bash
sudo cat /etc/nginx/sites-enabled/customer-portal
```

The relevant configuration was:

```nginx
server {
    listen 80 default_server;
    listen [::]:80 default_server;

    server_name _;

    root /var/www/customer-portal/current/public;
    index index.html;

    location / {
        try_files $uri $uri/ =404;
    }
}
```

The configuration appeared correct.

However, I noticed that the document root depended on a deployment directory named `current`.

This led me to investigate the filesystem.

### 5. Investigate the Document Root

I inspected the deployment directory:

```bash
ls -la /var/www/customer-portal/
```

Then I attempted to inspect the `current` directory:

```bash
ls -la /var/www/customer-portal/current
```

The output revealed:

```text
current -> /var/www/customer-portal/releases/2026.12.19
```

The symlink pointed to a release directory that did not exist.

This explained why Nginx could not locate the requested website.

### 6. Repair the Deployment Symlink

I removed the broken symlink:

```bash
sudo rm /var/www/customer-portal/current
```

Then I recreated it to point to the existing release:

```bash
sudo ln -sfn \
    /var/www/customer-portal/releases/2026.12.20 \
    /var/www/customer-portal/current
```

I verified that the deployment directory was accessible:

```bash
ls -la /var/www/customer-portal/current
```

The `public` directory was now visible.

### 7. Verify the Website

Finally, I sent another HTTP request:

```bash
curl http://localhost:80
```

The server successfully returned the Customer Portal HTML page.

The expected heading was present:

```html
<h1>Customer Portal</h1>
```

The website was accessible again.

---

## Root Cause

The Nginx virtual host configuration referenced:

```text
/var/www/customer-portal/current/public
```

However, `current` was a symbolic link pointing to a nonexistent release:

```text
/var/www/customer-portal/releases/2026.12.19
```

The actual deployed release was:

```text
/var/www/customer-portal/releases/2026.12.20
```

Consequently, Nginx could not locate the requested resource and returned HTTP `404 Not Found`.

## Resolution

Recreated the `current` symbolic link to point to the existing deployment release.

No Nginx configuration changes or package reinstallation were necessary.

## Lessons Learned

- A listening port does not guarantee that the website is functioning correctly.
- An HTTP response helps identify whether the web server is processing requests.
- A valid Nginx configuration does not guarantee that its document root exists.
- Symbolic links should be inspected when applications use release-based deployment directories.
- `ls -l` helps identify file types, ownership, permissions, and symbolic links.
- `readlink` can help identify symbolic link targets.
- Always verify the website after applying a fix.

## Troubleshooting Flow

```text
Check listening ports
        |
        v
Is port 80 listening?
        |
   +----+----+
   |         |
  Yes        No
   |         |
   v         v
 Test HTTP  Inspect service
   |         status
   v
HTTP response
   |
   v
Identify web server
   |
   v
Inspect configuration
   |
   v
Inspect enabled virtual hosts
   |
   v
Check document root
   |
   v
Inspect filesystem and symlinks
   |
   v
Repair deployment pointer
   |
   v
Verify HTTP response
   |
   v
   Resolved
```

**Final Status: RESOLVED**



## My TroubleShooting Command Flow

```bash
rikka@Miko-server:~$ ss -tulpn
Netid   State    Recv-Q   Send-Q             Local Address:Port       Peer Address:Port   Process   
udp     UNCONN   0        0                     127.0.0.54:53              0.0.0.0:*                
udp     UNCONN   0        0                  127.0.0.53%lo:53              0.0.0.0:*                
udp     UNCONN   0        0          192.168.56.104%enp0s8:68              0.0.0.0:*                
udp     UNCONN   0        0               10.0.2.15%enp0s3:68              0.0.0.0:*                
udp     UNCONN   0        0                      127.0.0.1:323             0.0.0.0:*                
udp     UNCONN   0        0                          [::1]:323                [::]:*                
tcp     LISTEN   0        4096               127.0.0.53%lo:53              0.0.0.0:*                
tcp     LISTEN   0        4096                  127.0.0.54:53              0.0.0.0:*                
tcp     LISTEN   0        200                    127.0.0.1:5432            0.0.0.0:*                
tcp     LISTEN   0        511                      0.0.0.0:80              0.0.0.0:*                
tcp     LISTEN   0        4096                     0.0.0.0:22              0.0.0.0:*                
tcp     LISTEN   0        511                         [::]:80                 [::]:*                
tcp     LISTEN   0        4096                        [::]:22                 [::]:*                
rikka@Miko-server:~$ curl http://localhost:80
<html>
<head><title>404 Not Found</title></head>
<body>
<center><h1>404 Not Found</h1></center>
<hr><center>nginx/1.28.3 (Ubuntu)</center>
</body>
</html>
rikka@Miko-server:~$ ls /var
backups  cache  crash  lib  local  lock  log  mail  opt  run  snap  spool  tmp  www
rikka@Miko-server:~$ ls /etc/nginx/
conf.d          koi-utf     modules-available  proxy_params     sites-enabled  win-utf
fastcgi.conf    koi-win     modules-enabled    scgi_params      snippets
fastcgi_params  mime.types  nginx.conf         sites-available  uwsgi_params
rikka@Miko-server:~$ sudo cat /etc/nginx/nginx.conf 
[sudo: authenticate] Password:             
user www-data;
worker_processes auto;
worker_cpu_affinity auto;
pid /run/nginx.pid;
error_log /var/log/nginx/error.log;
include /etc/nginx/modules-enabled/*.conf;

events {
	worker_connections 768;
	# multi_accept on;
}

http {

	##
	# Basic Settings
	##

	sendfile on;
	tcp_nopush on;
	types_hash_max_size 2048;
	server_tokens build; # Recommended practice is to turn this off

	# server_names_hash_bucket_size 64;
	# server_name_in_redirect off;

	include /etc/nginx/mime.types;
	default_type application/octet-stream;

	##
	# SSL Settings
	##

	ssl_protocols TLSv1.2 TLSv1.3; # Dropping SSLv3 (POODLE), TLS 1.0, 1.1
	ssl_prefer_server_ciphers off; # Don't force server cipher order.

	##
	# Logging Settings
	##

	access_log /var/log/nginx/access.log;

	##
	# Gzip Settings
	##

	gzip on;

	# gzip_vary on;
	# gzip_proxied any;
	# gzip_comp_level 6;
	# gzip_buffers 16 8k;
	# gzip_http_version 1.1;
	# gzip_types text/plain text/css application/json application/javascript text/xml application/xml application/xml+rss text/javascript;

	##
	# Virtual Host Configs
	##

	include /etc/nginx/conf.d/*.conf;
	include /etc/nginx/sites-enabled/*;
}


#mail {
#	# See sample authentication script at:
#	# http://wiki.nginx.org/ImapAuthenticateWithApachePhpScript
#
#	# auth_http localhost/auth.php;
#	# pop3_capabilities "TOP" "USER";
#	# imap_capabilities "IMAP4rev1" "UIDPLUS";
#
#	server {
#		listen     localhost:110;
#		protocol   pop3;
#		proxy      on;
#	}
#
#	server {
#		listen     localhost:143;
#		protocol   imap;
#		proxy      on;
#	}
#}
rikka@Miko-server:~$ ls /etc/nginx/conf.d/
rikka@Miko-server:~$ sudo ls /etc/nginx/conf.d/ -a
.  ..
rikka@Miko-server:~$ sudo ls /etc/nginx/sites-enabled/ -a
.  ..  customer-portal
rikka@Miko-server:~$ sudo ls /etc/nginx/sites-available/ -a
.  ..  customer-portal	default
rikka@Miko-server:~$ sudo cat /etc/nginx/sites-enabled/customer-portal 
server {
    listen 80 default_server;
    listen [::]:80 default_server;

    server_name _;

    root /var/www/customer-portal/current/public;
    index index.html;

    access_log /var/log/nginx/customer-portal.access.log;
    error_log  /var/log/nginx/customer-portal.error.log warn;

    location / {
        try_files $uri $uri/ =404;
    }
}
rikka@Miko-server:~$ ls /var/www/customer-portal/current/ -a
ls: cannot access '/var/www/customer-portal/current/': No such file or directory
rikka@Miko-server:~$ ls /var/www/customer-portal/ -a
.  ..  current  releases
rikka@Miko-server:~$ ls /var/www/customer-portal/current 
/var/www/customer-portal/current
rikka@Miko-server:~$ ls /var/www/customer-portal/current -a
/var/www/customer-portal/current
rikka@Miko-server:~$ ls /var/www/customer-portal/current -al
lrwxrwxrwx 1 root root 44 Dec 20 04:16 /var/www/customer-portal/current -> /var/www/customer-portal/releases/2026.12.19
rikka@Miko-server:~$ sudo rm /var/www/customer-portal/current 
rikka@Miko-server:~$ sudo -sfn /var/www/customer-portal/releases/2026.12.20 /var/www/customer-portal/current
invalid option provided
usage: sudo -h | -K | -k | -V
usage: sudo [-ABbknS] [-p prompt] [-D directory] [-g group] [-u user] [-i | -s] [command [arg ...]]
usage: sudo -v [-ABknS] [-p prompt] [-g group] [-u user]
usage: sudo -l [-ABknS] [-p prompt] [-U user] [-g group] [-u user] [command [arg ...]]
usage: sudo -e [-ABknS] [-p prompt] [-D directory] [-g group] [-u user] file ...
rikka@Miko-server:~$ sudo ln -sfn /var/www/customer-portal/releases/2026.12.20 /var/www/customer-portal/current
rikka@Miko-server:~$ ls /var/www/customer-portal/current
public
rikka@Miko-server:~$ curl http://localhost:80
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Customer Portal</title>
</head>
<body>
  <main>
    <h1>Customer Portal</h1>
    <p>The customer portal deployment is online.</p>
    <small>Release: 2026.12.20</small>
  </main>
</body>
</html>
rikka@Miko-server:~$ 
```
