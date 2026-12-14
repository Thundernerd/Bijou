/// Base URL of the upstream server: the tracker OAuth proxy (`/auth`), log
/// uploads (`/logs`) and Discord posters (`/posters`).
// VyseTV: never call upstream's own services (their trademark rules); trackers live elsewhere in VyseTV.
const String appServerBaseUrl = 'https://invalid.invalid';
