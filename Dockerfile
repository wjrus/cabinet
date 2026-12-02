# syntax=docker/dockerfile:1
ARG RUBY_VERSION=3.4.13
FROM ruby:${RUBY_VERSION}-slim-trixie AS base

WORKDIR /rails
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y ca-certificates curl libpq5 libvips42t64 tesseract-ocr tesseract-ocr-eng && \
    rm -rf /var/lib/apt/lists/*

ENV RAILS_ENV=production \
    BUNDLE_DEPLOYMENT=1 \
    BUNDLE_PATH=/usr/local/bundle \
    BUNDLE_WITHOUT=development:test

FROM base AS build
RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y build-essential libpq-dev pkg-config && \
    rm -rf /var/lib/apt/lists/*

COPY Gemfile Gemfile.lock ./
RUN bundle install && \
    rm -rf /usr/local/bundle/ruby/*/cache && \
    bundle exec bootsnap precompile -j 1 --gemfile

COPY . .
# Normalize checkout permissions before copying the source into the non-root runtime.
RUN chmod -R u=rwX,go=rX /rails && \
    bundle exec bootsnap precompile -j 1 app/ lib/ && \
    APP_HOST=assets.example.invalid SECRET_KEY_BASE_DUMMY=1 bin/rails assets:precompile

FROM base
COPY --from=build /usr/local/bundle /usr/local/bundle
COPY --from=build /rails /rails
RUN groupadd --gid 1000 rails && \
    useradd --uid 1000 --gid 1000 --create-home --shell /usr/sbin/nologin rails && \
    chown -R rails:rails storage log tmp

ENV HOME=/home/rails
USER rails
EXPOSE 3000
ENTRYPOINT ["/rails/bin/docker-entrypoint"]
CMD ["bin/rails", "server", "-b", "0.0.0.0"]
