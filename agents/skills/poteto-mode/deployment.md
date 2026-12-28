# Verifying a new public hostname

Wait until the record is published before resolving the name. An early lookup can cache a negative answer after the service goes live.

Check the expected response over the normal connection. If the name still fails to resolve, compare with `curl --doh-url https://cloudflare-dns.com/dns-query https://<hostname>`. Use this only for public names. Keep private and split DNS names on their intended resolver.

If only the public check succeeds, report the local resolution gap separately. Check the record and resolver before retrying deployment or changing credentials.
