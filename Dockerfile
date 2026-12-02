FROM rakudo-star:latest
RUN apt-get update && apt-get install -y --no-install-recommends libssl-dev && rm -rf /var/lib/apt/lists/*
RUN zef install --/test Cro::WebApp::Template
WORKDIR /app
