#!/bin/bash

read -p "enter location [default: salzburg]: " user_location

if [ -z "$user_location" ]; then
    LAT="47.8095"
    LON="13.0550"
    echo "no location specified. using default: salzburg"
else
    GEO_URL="https://geocoding-api.open-meteo.com/v1/search?name=$(echo "$user_location" | sed 's/ /+/g')&count=1&language=en&format=json"
    
    LAT=$(curl -s "$GEO_URL" | python3 -c "import sys, json; data=json.load(sys.stdin); results=data.get('results'); print(results[0]['latitude']) if results else print('')")
    LON=$(curl -s "$GEO_URL" | python3 -c "import sys, json; data=json.load(sys.stdin); results=data.get('results'); print(results[0]['longitude']) if results else print('')")
    
    if [ -z "$LAT" ] || [ -z "$LON" ]; then
        echo "location '$user_location' not found. falling back to salzburg."
        LAT="47.8095"
        LON="13.0550"
    else
        echo "location found. loading weather for $user_location..."
    fi
fi

TZ="Europe/Vienna"

curl -s -L "https://api.open-meteo.com/v1/forecast?latitude=${LAT}&longitude=${LON}&hourly=temperature_2m,relative_humidity_2m,precipitation_probability,weathercode&daily=temperature_2m_max,temperature_2m_min,sunrise,sunset&forecast_days=5&timezone=${TZ}" | python3 -c '
import sys
import json
from datetime import datetime, timedelta

try:
    data = json.load(sys.stdin)
except Exception as e:
    print("error loading weather data. no valid response from api.")
    sys.exit(1)

times = data["hourly"]["time"]
temps = data["hourly"]["temperature_2m"]
codes = data["hourly"]["weathercode"]
probs = data["hourly"]["precipitation_probability"]

daily_times = data["daily"]["time"]
daily_maxs = data["daily"]["temperature_2m_max"]
sunrises = data["daily"]["sunrise"]
sunsets = data["daily"]["sunset"]

daily_sun = {}
daily_full_max = {}
for i in range(len(daily_times)):
    d_str = datetime.fromisoformat(daily_times[i]).strftime("%A %d. %B %Y").lower()
    sr = datetime.fromisoformat(sunrises[i]).strftime("%H:%M")
    ss = datetime.fromisoformat(sunsets[i]).strftime("%H:%M")
    daily_sun[d_str] = (sr, ss)
    daily_full_max[d_str] = daily_maxs[i]

def get_moon_info(dt):
    known_new_moon = datetime(2000, 1, 6, 18, 14)
    diff = dt - known_new_moon
    days = diff.total_seconds() / 86400
    cycle = 29.5305877057
    age = days % cycle
    
    import math
    illumination = round((1 - math.cos(2 * math.pi * age / cycle)) / 2 * 100)
    
    if illumination > 95:
        icon = "🌕"
    elif illumination < 5:
        icon = "🌑"
    elif age < cycle / 2:
        icon = "🌔" if illumination > 50 else "🌒"
    else:
        icon = "🌖" if illumination > 50 else "🌘"
        
    return icon, illumination, round(age, 1)

def get_weather_desc(code):
    mapping = {
        0: "clear",
        1: "mainly clear",
        2: "partly cloudy",
        3: "overcast",
        45: "foggy",
        48: "depositing rime fog",
        51: "light drizzle",
        53: "moderate drizzle",
        55: "dense drizzle",
        56: "light freezing drizzle",
        57: "dense freezing drizzle",
        61: "slight rain",
        63: "moderate rain",
        65: "heavy rain",
        66: "light freezing rain",
        67: "heavy freezing rain",
        71: "slight snow fall",
        73: "moderate snow fall",
        75: "heavy snow fall",
        77: "snow grains",
        80: "slight rain showers",
        81: "moderate rain showers",
        82: "violent rain showers",
        85: "slight snow showers",
        86: "heavy snow showers",
        95: "thunderstorm",
        96: "thunderstorm with slight hail",
        99: "thunderstorm with heavy hail"
    }
    return mapping.get(code, "unknown")

now = datetime.now()
current_hour = (now.hour // 3) * 3
start_time = now.replace(hour=current_hour, minute=0, second=0, microsecond=0) - timedelta(hours=6)

total_hours = 96 - 4 - 3

valid_entries = []
for i in range(len(times)):
    t = datetime.fromisoformat(times[i])
    if t >= start_time and t < start_time + timedelta(hours=total_hours):
        if t.hour % 3 == 0:
            valid_entries.append((t, temps[i], codes[i], probs[i]))

from collections import defaultdict
grouped_days = defaultdict(list)
for t, temp, code, prob in valid_entries:
    grouped_days[t.strftime("%A %d. %B %Y").lower()].append((t, temp, code, prob))

is_first_day = True
for date_str, entries in grouped_days.items():
    if not entries:
        continue
    
    if not is_first_day:
        print("──────────────────────────────────────────────────")
    else:
        is_first_day = False
    
    dt_obj = entries[0][0]
    moon_icon, moon_illum, moon_age = get_moon_info(dt_obj)
    sun_times = daily_sun.get(date_str, ("--:--", "--:--"))
    
    full_max_temp = daily_full_max.get(date_str, max(entries, key=lambda x: x[1])[1])
    
    day_hourly_entries = []
    for i in range(len(times)):
        t = datetime.fromisoformat(times[i])
        if t.strftime("%A %d. %B %Y").lower() == date_str and t.hour % 3 == 0:
            day_hourly_entries.append((t, temps[i]))
            
    if day_hourly_entries:
        max_entry = max(day_hourly_entries, key=lambda x: x[1])
        max_time = max_entry[0].strftime("%H:%M")
    else:
        max_time = "00:00"
    
    if full_max_temp <= -1:
        max_color = "\033[97m"
    elif full_max_temp <= 15:
        max_color = "\033[34m"
    elif full_max_temp <= 25:
        max_color = "\033[32m"
    elif full_max_temp <= 30:
        max_color = "\033[33m"
    elif full_max_temp <= 35:
        max_color = "\033[31m"
    else:
        max_color = "\033[35m"
    
    reset = "\033[0m"
    
    print(f"──────>>>────── \033[1m{date_str}\033[0m | {max_color}{full_max_temp}°@{max_time}{reset}")
    print(f"☀️ {sun_times[0]} - {sun_times[1]}")
    print(f"{moon_icon} {moon_illum}% moon@{moon_age} days")
    
    for t, temp, code, prob in entries:
        if temp <= -1:
            color = "\033[97m"
        elif temp <= 15:
            color = "\033[34m"
        elif temp <= 25:
            color = "\033[32m"
        elif temp <= 30:
            color = "\033[33m"
        elif temp <= 35:
            color = "\033[31m"
        else:
            color = "\033[35m"
        
        time_formatted = t.strftime("%H:%M")
        weather_desc = get_weather_desc(code)
        
        if temp > 35:
            skull = "👹 "
        elif temp > 30:
            skull = "💀 "
        else:
            skull = "   "
        
        if prob > 0:
            rain_right = f"\033[94m💧{prob}%\033[0m"
        else:
            rain_right = ""
        
        print(f"  {time_formatted}: {skull}{color}{temp:>5}°{reset}     {weather_desc:<22} {rain_right}")
'
