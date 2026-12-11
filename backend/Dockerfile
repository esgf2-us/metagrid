FROM python:3.12-slim

ENV PYTHONUNBUFFERED=1

RUN apt-get update \
    # dependencies for building Python packages
    && apt-get install -y build-essential \
    # psycopg2 dependencies
    && apt-get install -y libpq-dev \
    # Translations dependencies
    && apt-get install -y gettext \
    # cleaning up unused files
    && apt-get purge -y --auto-remove -o APT::AutoRemove::RecommendsImportant=false \
    && rm -rf /var/lib/apt/lists/*

RUN groupadd --system --gid 1000 django && \
    useradd --system --create-home --uid 1000 --gid django django

# Requirements are installed here to ensure they will be cached.
COPY requirements /requirements
RUN pip3 install --upgrade pip
RUN pip3 install setuptools --upgrade
RUN pip3 install --no-cache-dir -r /requirements/local.txt

COPY . /app

WORKDIR /app

RUN mkdir -p /app/staticfiles/.well-known \
    && cyclonedx-py requirements requirements/base.txt --output-format json --output-file /app/staticfiles/.well-known/bom
RUN METAGRID_SEARCH_URL=https://example.invalid \
    METAGRID_SOCIAL_AUTH_GLOBUS_KEY=build \
    METAGRID_SOCIAL_AUTH_GLOBUS_SECRET=build \
    python manage.py collectstatic --noinput

USER django
EXPOSE 5000
CMD ["/usr/local/bin/gunicorn", "-c", "gunicorn_conf.py", "config.wsgi", "--chdir=/app"]
