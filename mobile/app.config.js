// app.json is the config. This only adds Android's google-services.json (Firebase, for push) when
// the EAS build has it as the secret file variable GOOGLE_SERVICES_JSON. The file is never committed;
// without it the app builds and runs, and Android push stays off.
module.exports = ({ config }) =>
  process.env.GOOGLE_SERVICES_JSON
    ? { ...config, android: { ...config.android, googleServicesFile: process.env.GOOGLE_SERVICES_JSON } }
    : config;
