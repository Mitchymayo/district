"""Uses District the way a person does, with the real mouse, and takes pictures.

Windows only, and it moves windows around, so it is meant for the test machine:
    python verify/drive.py <district.exe> <folder for the pictures>
"""
import ctypes as c
import ctypes.wintypes as w
import subprocess, sys, time
from pathlib import Path

from PIL import ImageGrab

exe, out = (Path(p).resolve() for p in sys.argv[1:3])
out.mkdir(parents=True, exist_ok=True)
user, dwm = c.windll.user32, c.windll.dwmapi
user.SetProcessDpiAwarenessContext(c.c_void_p(-4))
for f in (user.FindWindowW, user.GetForegroundWindow, user.FindWindowExW):
    f.restype = w.HWND
user.FindWindowExW.argtypes = [w.HWND, w.HWND, w.LPCWSTR, w.LPCWSTR]
user.SendMessageW.restype = c.c_void_p
user.SendMessageW.argtypes = user.PostMessageW.argtypes = [w.HWND, w.UINT, c.c_size_t, c.c_ssize_t]
user.GetMenuItemRect.argtypes = [w.HWND, c.c_void_p, w.UINT, c.POINTER(w.RECT)]
user.GetMenuStringW.argtypes = [c.c_void_p, w.UINT, w.LPWSTR, c.c_int, w.UINT]
user.GetMenuItemCount.argtypes = [c.c_void_p]
dwm.DwmGetWindowAttribute.argtypes = [w.HWND, w.DWORD, c.c_void_p, w.DWORD]
failed = []


def check(ok, what):
    print(("ok    " if ok else "FAIL  ") + what, flush=True)
    if not ok:
        failed.append(what)


def picture(name):
    ImageGrab.grab().save(out / f"{name}.png")


def until(test, secs=10):
    end = time.time() + secs
    while time.time() < end:
        got = test()
        if got:
            return got
        time.sleep(0.05)


def click(x, y):
    user.SetCursorPos(x, y)
    time.sleep(0.15)
    user.mouse_event(2, 0, 0, 0, 0)
    user.mouse_event(4, 0, 0, 0, 0)


def seen(h):
    r = w.RECT()
    dwm.DwmGetWindowAttribute(h, 9, c.byref(r), c.sizeof(r))
    return r.left, r.top, r.right, r.bottom


class Icon(c.Structure):
    _fields_ = [("size", w.DWORD), ("hwnd", w.HWND), ("id", w.UINT), ("guid", c.c_byte * 16)]


def click_icon():
    """Windows 11 keeps new icons behind the small arrow, so it may take two clicks."""
    for _ in range(2):
        r, icon = w.RECT(), Icon(c.sizeof(Icon), user.FindWindowW("District", None), 1)
        if c.windll.shell32.Shell_NotifyIconGetRect(c.byref(icon), c.byref(r)) < 0:
            print("no icon rect")
            return
        click((r.left + r.right) // 2, (r.top + r.bottom) // 2)
        time.sleep(1)
        picture("0-tray")
        if user.FindWindowW("#32768", None):
            return True


def on_top(windows):
    """Nothing covers the middle of these windows."""
    user.WindowFromPoint.restype = user.GetAncestor.restype = w.HWND
    user.GetAncestor.argtypes = [w.HWND, w.UINT]
    for h in windows:
        l, t, r, b = seen(h)
        if user.GetAncestor(user.WindowFromPoint(w.POINT((l + r) // 2, (t + b) // 2)), 2) != h:
            return False
    return True


def menu():
    """Opens the menu the way a click on the icon does, and reads it: (text, where it is)."""
    tray = user.FindWindowW("District", None)
    user.SetCursorPos(area.right - 60, area.bottom - 20)
    user.PostMessageW(tray, 0x8001, 0, 0x0202)
    m = until(lambda: user.FindWindowW("#32768", None), 5)
    if not m:
        return []
    time.sleep(0.4)
    handle = user.SendMessageW(m, 0x01E1, 0, 0)
    items = []
    for i in range(user.GetMenuItemCount(handle)):
        text, r = c.create_unicode_buffer(300), w.RECT()
        user.GetMenuStringW(handle, i, text, 300, 0x400)
        user.GetMenuItemRect(None, handle, i, c.byref(r))
        items.append((text.value, ((r.left + r.right) // 2, (r.top + r.bottom) // 2)))
    return items


def pick(start):
    items = menu()
    found = next((at for text, at in items if text.startswith(start)), None)
    check(found, f"the menu has '{start}' in {[t for t, _ in items if t]}")
    if found:
        click(*found)
    else:
        user.keybd_event(0x1B, 0, 0, 0)
        user.keybd_event(0x1B, 0, 2, 0)
    time.sleep(1)


def close_menu():
    user.keybd_event(0x1B, 0, 0, 0)
    user.keybd_event(0x1B, 0, 2, 0)
    time.sleep(0.3)


def tk(title, place, least=1, maximized=False):
    code = (f"import tkinter as t; r=t.Tk(); r.title({title!r}); r.geometry({place!r}); r.minsize({least},100); "
            f"r.configure(bg='#888'); t.Label(r,text={title!r},font=('Segoe UI',30)).pack(expand=1); "
            + ("r.state('zoomed'); " if maximized else "") + "r.mainloop()")
    started.append(subprocess.Popen([sys.executable, "-c", code]))
    return until(lambda: user.FindWindowW(None, title))


area = w.RECT()
user.SystemParametersInfoW(48, 0, c.byref(area), 0)
full = (area.left, area.top, area.right, area.bottom)
WIDE = area.right - area.left
started = [subprocess.Popen([str(exe)])]
app = started[0]
try:
    check(until(lambda: user.FindWindowW("District", None)), "it starts")
    check(subprocess.run([str(exe)], timeout=10).returncode == 0 and app.poll() is None, "a second copy closes itself")
    time.sleep(1)
    started += [subprocess.Popen(["notepad.exe"]) for _ in range(2)]
    until(lambda: user.FindWindowExW(None, user.FindWindowW("Notepad", None), "Notepad", None))
    pads = [user.FindWindowW("Notepad", None)]
    pads.append(user.FindWindowExW(None, pads[0], "Notepad", None))
    a = tk("Alpha", "400x300+50+60")
    time.sleep(0.5)
    user.SetForegroundWindow(pads[0])
    time.sleep(0.5)
    before = [seen(h) for h in pads]
    items = menu()
    picture("1-menu")
    texts = [t for t, _ in items]
    check(any(t.startswith("Writing: Notepad") for t in texts), f"two Notepads are suggested together: {texts}")
    check(not any("Python" in t for t in texts), "a single window is not a group")
    close_menu()

    check(click_icon(), "a real click on the tray icon opens the menu")
    close_menu()
    close_menu()
    user.SetForegroundWindow(a)
    time.sleep(0.5)
    pick("Writing")
    picture("2-two-side-by-side")
    l, r = sorted(seen(h) for h in pads)
    check((l[0], l[1], r[2], r[3]) == full and l[2] == r[0] and l[3] == r[3], f"two windows fill the screen and touch: {l} {r}, room {full}")
    check(on_top(pads), "both are in front of everything else")
    check(abs((l[2] - l[0]) - WIDE // 2) <= 1, "each gets half")
    pick("Put Last Group Back")
    picture("3-put-back")
    check([seen(h) for h in pads] == before, "Put Last Group Back returns both to where they were")

    b = tk("Beta", "400x300+150+160", least=int(WIDE * 0.6))
    g = tk("Gamma", "400x300+250+260", maximized=True)
    time.sleep(1)
    group = next((t for t, _ in menu() if "Python" in t), "Python")
    close_menu()
    pick(group)
    picture("4-three-with-a-wide-one")
    s = {n: seen(h) for n, h in (("a", a), ("b", b), ("g", g))}
    inside = all(x[0] >= full[0] and x[1] >= full[1] and x[2] <= full[2] and x[3] <= full[3] for x in s.values())
    check(inside, f"three windows stay on the screen: {s}")
    check(s["b"][2] - s["b"][0] >= int(WIDE * 0.6), "a window that needs more room gets it")
    boxes = list(s.values())
    touching = all(x[2] <= y[0] or y[2] <= x[0] or x[3] <= y[1] or y[3] <= x[1] for i, x in enumerate(boxes) for y in boxes[i + 1:])
    check(on_top((a, b, g)), "all three are in front of everything else")
    check(touching, "and none of them overlap")
    check(sum((x[2] - x[0]) * (x[3] - x[1]) for x in boxes) == WIDE * (area.bottom - area.top), "with no gap between them")
    pick("Put Last Group Back")
    check(user.IsZoomed(g), "a maximized window is maximized again")

    d = tk("Delta", "400x300+350+60")
    time.sleep(0.8)
    pick(group)
    picture("5-four-quarters")
    check(len({seen(h) for h in (a, b, g, d)}) == 4, "four windows get four places")
    pick("Start with Windows")
    run = subprocess.run(["reg", "query", r"HKCU\Software\Microsoft\Windows\CurrentVersion\Run", "/v", "District"], capture_output=True, text=True)
    check("district.exe" in run.stdout, "Start with Windows is saved")
    pick("Start with Windows")
    run = subprocess.run(["reg", "query", r"HKCU\Software\Microsoft\Windows\CurrentVersion\Run", "/v", "District"], capture_output=True)
    check(run.returncode != 0, "and removed again")
    pick("Quit District")
    check(until(lambda: app.poll() is not None, 5) and app.returncode == 0, "Quit ends it cleanly")
finally:
    picture("6-last")
    for p in started:
        p.kill()

print(f"\n{len(failed)} failed" if failed else "\nall passed")
sys.exit(bool(failed))
