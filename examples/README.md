# Examples

Copy one to `terraform.tfvars` in the root folder and change the values.

| File | Sets up |
|------|---------|
| `first-test.tfvars.example` | Your own address is allowed too, and the WAF only logs. For setting up, not for keeping |
| `private-listener.tfvars.example` | Relay without any public access, for a cluster that already reaches the VNet |

Each also needs the two `TF_VAR_tls_certificate_*` environment variables.
