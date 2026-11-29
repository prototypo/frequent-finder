#!/usr/bin/python3
"""A script card for Frequent Finder Deck: today's weather for the places below.

To use it, copy this file to the Scripts folder of your FF Human vault and keep it executable.
The Deck runs it each morning, and when you press R on the card. The file name is the card's name.

The numbers come from open-meteo.com: free, no account, no key. Change PLACES for your own places.
The first place decides the card's picture.
"""
import json
import sys
import urllib.parse
import urllib.request

# Name, latitude, longitude, a forecast page for people, and the name of that page's site.
PLACES = [
    ("Mission Beach QLD", -17.87, 146.11, "https://www.willyweather.com.au/qld/far-north/mission-beach.html", "WillyWeather"),
    ("Canberra ACT", -35.28, 149.13, "https://www.willyweather.com.au/act/canberra/canberra.html", "WillyWeather"),
    ("Melbourne VIC", -37.81, 144.96, "https://www.willyweather.com.au/vic/melbourne/melbourne.html", "WillyWeather"),
    ("Sydney NSW", -33.87, 151.21, "https://www.willyweather.com.au/nsw/sydney/sydney.html", "WillyWeather"),
]

# The service's weather code (WMO): emoji, words, and the picture in Backgrounds/Weather of the FF Claude vault.
CODES = {
    0: ("☀️", "Sunny", "sunny"), 1: ("🌤️", "Mostly sunny", "sunny"),
    2: ("⛅", "Partly cloudy", "partly-cloudy"), 3: ("☁️", "Overcast", "overcast"),
    45: ("🌫️", "Fog", "fog"), 48: ("🌫️", "Freezing fog", "fog"),
    51: ("🌦️", "Light drizzle", "showers"), 53: ("🌦️", "Drizzle", "showers"), 55: ("🌦️", "Heavy drizzle", "showers"),
    56: ("🌦️", "Freezing drizzle", "showers"), 57: ("🌦️", "Freezing drizzle", "showers"),
    61: ("🌧️", "Light rain", "rain"), 63: ("🌧️", "Rain", "rain"), 65: ("🌧️", "Heavy rain", "rain"),
    66: ("🌧️", "Freezing rain", "rain"), 67: ("🌧️", "Freezing rain", "rain"),
    71: ("🌨️", "Light snow", "overcast"), 73: ("🌨️", "Snow", "overcast"), 75: ("🌨️", "Heavy snow", "overcast"),
    77: ("🌨️", "Snow", "overcast"),
    80: ("🌦️", "Light showers", "showers"), 81: ("🌦️", "Showers", "showers"), 82: ("🌧️", "Heavy showers", "rain"),
    85: ("🌨️", "Snow showers", "overcast"), 86: ("🌨️", "Snow showers", "overcast"),
    95: ("⛈️", "Thunderstorms", "storm"), 96: ("⛈️", "Thunderstorms with hail", "storm"),
    99: ("⛈️", "Thunderstorms with hail", "storm"),
}
COMPASS = ["N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW", "NW", "NNW"]
# From this wind speed a dry day gets the "wind" picture.
WINDY_KMH = 40


def compass(degrees):
    return COMPASS[round(degrees / 22.5) % 16]


def group(place, day):
    """The lines of one place. `day` is the service's "daily" data, with one value in each list."""
    name, _, _, link, site = place
    emoji, words, _ = CODES.get(day["weather_code"][0], ("🌡️", "No description", "overcast"))
    low, high = round(day["temperature_2m_min"][0]), round(day["temperature_2m_max"][0])
    rain = day["precipitation_probability_max"][0]
    wind = f"wind {compass(day['wind_direction_10m_dominant'][0])} {round(day['wind_speed_10m_max'][0])} km/h"
    conditions = [words] + ([f"rain {round(rain)}%"] if rain is not None else []) + [wind]
    return [f"## {name}", f"# {emoji} {low}–{high}°", " · ".join(conditions), f"- [Full forecast]({link}) {site}", ""]


def picture(day):
    code = day["weather_code"][0]
    if code <= 3 and day["wind_speed_10m_max"][0] >= WINDY_KMH:
        return "wind"
    return CODES.get(code, ("", "", "overcast"))[2]


def card(days):
    """The whole card. `days` has the "daily" data of each place, in the order of PLACES."""
    lines = [f"picture: {picture(days[0])}"]
    for place, day in zip(PLACES, days):
        lines += group(place, day)
    return "\n".join(lines)


def fetch():
    query = urllib.parse.urlencode({
        "latitude": ",".join(str(p[1]) for p in PLACES),
        "longitude": ",".join(str(p[2]) for p in PLACES),
        "daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,"
                 "wind_speed_10m_max,wind_direction_10m_dominant",
        "timezone": "auto",
        "forecast_days": 1,
    })
    with urllib.request.urlopen("https://api.open-meteo.com/v1/forecast?" + query, timeout=30) as reply:
        data = json.load(reply)
    # One place gives one object; more places give a list.
    return [d["daily"] for d in (data if isinstance(data, list) else [data])]


def check():
    """`Weather.py --check` tests the card's form with made-up numbers, with no network."""
    def day(code, low, high, rain, wind, direction):
        return {"weather_code": [code], "temperature_2m_min": [low], "temperature_2m_max": [high],
                "precipitation_probability_max": [rain], "wind_speed_10m_max": [wind], "wind_direction_10m_dominant": [direction]}
    text = card([day(95, 23.6, 30.4, 100, 13.2, 350), day(51, 12.4, 20.6, 71, 23.1, 302), day(0, 9, 19, None, 45, 180), day(1234, 1, 2, 0, 0, 0)])
    assert text.startswith("picture: storm\n## Mission Beach QLD\n# ⛈️ 24–30°\nThunderstorms · rain 100% · wind N 13 km/h\n- [Full forecast](https://"), text
    assert "## Canberra ACT\n# 🌦️ 12–21°\nLight drizzle · rain 71% · wind WNW 23 km/h\n" in text, text
    assert "# ☀️ 9–19°\nSunny · wind S 45 km/h\n" in text, text
    assert "# 🌡️ 1–2°\nNo description · rain 0% · wind N 0 km/h\n" in text, text
    assert picture(day(0, 9, 19, 0, 45, 180)) == "wind" and picture(day(63, 9, 19, 0, 45, 180)) == "rain"
    print("ok")


if __name__ == "__main__":
    if sys.argv[1:] == ["--check"]:
        check()
    else:
        days = fetch()
        if len(days) != len(PLACES):
            sys.exit(f"The weather service gave {len(days)} places, not {len(PLACES)}.")
        print(card(days))
