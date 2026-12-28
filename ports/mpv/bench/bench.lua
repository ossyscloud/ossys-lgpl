-- video-bench's script in mpv: says how many pictures were played and dropped, or what seeks took. OSSys's own, BSD-3-Clause.
local mp = require("mp")
local seeks = tonumber(mp.get_opt("video-bench-seeks") or "0")
if seeks > 0 then
  local done, sum, from = 0, 0, nil
  mp.register_event("playback-restart", function()
    if from then sum = sum + (mp.get_time() - from) * 1000; done = done + 1; from = nil end
    if done >= seeks then print(string.format("video-bench: seek %.0f", sum / done)); mp.command("quit"); return end
    mp.add_timeout(0.3, function()
      local length = mp.get_property_number("duration", 3)
      from = mp.get_time()
      -- (Not in order, so that none is a step from the last.)
      mp.commandv("seek", tostring(((done * 2 + 1) % seeks + 0.4) / seeks * math.min(length, 60) * 0.9), "absolute+exact")
    end)
  end)
else
  local pictures, dropped = 0, 0
  mp.add_periodic_timer(0.1, function()
    if not mp.get_property_native("time-pos") then return end
    pictures = mp.get_property_number("estimated-frame-number", pictures)
    dropped = mp.get_property_number("frame-drop-count", 0) + mp.get_property_number("decoder-frame-drop-count", 0)
  end)
  mp.register_event("end-file", function() print(string.format("video-bench: played %d %d", pictures + 1, dropped)) end)
end
