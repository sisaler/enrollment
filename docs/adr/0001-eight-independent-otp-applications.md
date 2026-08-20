# Eight independent OTP applications

The platform is split into eight OTP applications (gateway, orchestrator, country rules, KYC, player store, scheduler, promo, notification), each with its own supervision tree, rather than one application with eight modules. The split is drawn so that the €20 grant and the welcome email are separate consumers with separate failure and retry behaviour — a failing email must never block or roll back a granted promo. They can be released separately or co-located on one node; the boundary is the supervision tree, not the deployment unit.
