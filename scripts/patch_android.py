from pathlib import Path
p=Path('android/app/src/main/AndroidManifest.xml')
s=p.read_text()
if 'android.permission.INTERNET' not in s:
    s=s.replace('<manifest xmlns:android="http://schemas.android.com/apk/res/android">','<manifest xmlns:android="http://schemas.android.com/apk/res/android">\n    <uses-permission android:name="android.permission.INTERNET" />')
s=s.replace('<application', '<application android:usesCleartextTraffic="true"', 1)
import re
s=re.sub(r'android:label="[^"]*"','android:label="NOOR نور"',s,1)
p.write_text(s)
