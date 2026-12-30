.pragma library
// Emergency numbers by country (ISO 3166 code from the locale or a setting).
// The first is the one to call when unsure. 112 is the fallback: it reaches
// the emergency services across the EU and many other countries, and most
// mobile phones route it anywhere. Kept short and to well-known numbers;
// tests/test_emergency_numbers.py checks the shape.

var byCountry = {
    IN: [{ number: "112", what: "Emergency" }, { number: "100", what: "Police" }, { number: "101", what: "Fire" }, { number: "108", what: "Ambulance" }],
    US: [{ number: "911", what: "Emergency" }],
    CA: [{ number: "911", what: "Emergency" }],
    MX: [{ number: "911", what: "Emergency" }],
    GB: [{ number: "999", what: "Emergency" }, { number: "112", what: "Emergency" }],
    IE: [{ number: "112", what: "Emergency" }, { number: "999", what: "Emergency" }],
    AU: [{ number: "000", what: "Emergency" }, { number: "112", what: "From a mobile" }],
    NZ: [{ number: "111", what: "Emergency" }],
    JP: [{ number: "110", what: "Police" }, { number: "119", what: "Fire and ambulance" }],
    KR: [{ number: "112", what: "Police" }, { number: "119", what: "Fire and ambulance" }],
    CN: [{ number: "110", what: "Police" }, { number: "120", what: "Ambulance" }, { number: "119", what: "Fire" }],
    BR: [{ number: "190", what: "Police" }, { number: "192", what: "Ambulance" }, { number: "193", what: "Fire" }],
    ZA: [{ number: "112", what: "From a mobile" }, { number: "10111", what: "Police" }, { number: "10177", what: "Ambulance" }],
    PK: [{ number: "15", what: "Police" }, { number: "1122", what: "Rescue" }],
    BD: [{ number: "999", what: "Emergency" }],
    LK: [{ number: "119", what: "Police" }, { number: "1990", what: "Ambulance" }],
    NP: [{ number: "100", what: "Police" }, { number: "102", what: "Ambulance" }],
    AE: [{ number: "999", what: "Police" }, { number: "998", what: "Ambulance" }, { number: "997", what: "Fire" }],
    SA: [{ number: "911", what: "Emergency" }],
    SG: [{ number: "999", what: "Police" }, { number: "995", what: "Fire and ambulance" }],
    MY: [{ number: "999", what: "Emergency" }],
    PH: [{ number: "911", what: "Emergency" }],
    ID: [{ number: "112", what: "Emergency" }],
    TH: [{ number: "191", what: "Police" }, { number: "1669", what: "Ambulance" }],
    RU: [{ number: "112", what: "Emergency" }]
};

var fallback = [{ number: "112", what: "Emergency" }];

function forCountry(code) {
    var c = String(code || "").toUpperCase();
    return byCountry[c] || fallback;
}

// the country from a locale name: en_IN -> IN, mr_IN.UTF-8 -> IN
function countryOf(locale) {
    var m = /_([A-Za-z]{2})/.exec(String(locale || ""));
    return m ? m[1].toUpperCase() : "";
}
