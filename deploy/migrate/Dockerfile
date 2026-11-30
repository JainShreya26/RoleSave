# Applies RoleSave's database migrations, then exits. It is built on the same
# image as the database, so it adds only a few kilobytes to download.
# Build it from the repository root:
#   docker build -f deploy/migrate/Dockerfile -t rolesave-migrate .
FROM public.ecr.aws/supabase/postgres:17.6.1.155

COPY supabase/migrations /rolesave/migrations
COPY deploy/migrate/migrate.sh /rolesave/migrate.sh

ENTRYPOINT ["/bin/sh", "/rolesave/migrate.sh"]
