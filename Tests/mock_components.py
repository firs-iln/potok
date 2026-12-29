from pathlib import Path
print('{"event":"core","versions":["test","test","test"]}')
print('{"event":"fetching","value":0.2}')
if Path(__file__).with_name('ready').exists():
    print('{"event":"ready"}')
else:
    print('{"event":"unavailable","message":"offline"}')
