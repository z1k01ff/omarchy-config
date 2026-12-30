# Панель і док як на ПК, з поправками для ноутбука: інший застосунок диктування
# (voxtype замість superwhisper) і швидше блокування, бо працює від батареї.
# Машини в моніторі завжди всі: у ssh ноутбука вони звуться інакше, ніж на ПК.
.bar.layout.tray |= map(select(.id != "superwhisper.panel"))
| .plugins += [{"id": "io.voxtype.settings"}]
| .idle = {"lock": 300, "screensaver": 150}
| .bar.layout.right |= map(if .id == "z1k01ff.sysmon" then .machines = "all" else . end)
