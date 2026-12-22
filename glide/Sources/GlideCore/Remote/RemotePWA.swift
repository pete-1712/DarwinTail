import Foundation

/// Embedded, zero-dependency iPhone Safari PWA ("Add to Home Screen") served directly by `RemoteServer`.
/// Kept inline so `GlideApp`, `glide serve`, and tests require no external bundle paths.
public enum RemotePWA {
    public static let iconSVG = ##"""
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512">
      <rect width="512" height="512" rx="116" fill="#0f0f0e"/>
      <rect x="18" y="18" width="476" height="476" rx="100" fill="none" stroke="#f7f5ef" stroke-opacity="0.1" stroke-width="8"/>
      <path d="M120 264L382 142L310 386L238 298L120 264Z" fill="#ff6b4a" stroke="#f7f5ef" stroke-width="14" stroke-linejoin="round"/>
      <path d="M238 298L382 142" stroke="#0f0f0e" stroke-width="12" stroke-linecap="round"/>
    </svg>
    """##

    public static let icon192PNGBase64 = "iVBORw0KGgoAAAANSUhEUgAAAMAAAADACAYAAABS3GwHAAAE0ElEQVR42u3cQW7UQBAF0DkBuQUSHIWrcHhWiGVQFixYJBnb3e6u+s/SXyEijf1fd/XMJI/HhtfLy5dX6ZeHS9kFCqWXPAwesERi8DAlEsKoG/D921cpnEgIii4zYLQrviLIGQzly79iC5U1mfWsWxZfYaAoBWHEC1YIGK52Y9vyK72MwLAdgrMvxkOWmd3ZovxWfVm5G2xXfg9T7t4NlF8gWFl+D03ugHAbAuWXigiUXyBQfoFgMADll0oIpq7+HoTsgmDYLmD0kehRSPkldhQy+kj0KGT1l9hdwOov0buA8ksCAgAEAOUXCAAQAN4H4J0f6fqOkNVf7AIACADGH0kfg6z+krgLACAAmP8l+hwAgAAAgACg/BJ4DgBAAABAAABAAABAAABAAABAAABAABABQAQAEQAkPX9+//ovAEhk8SsgAECmlR4AiS8+ABJdfGcAiS0+ABJdfAAkasavVn4AZOjhFgCJPdhWHH8AUPzDef3549DPAkDaFP+98lcdfwBQ/KdKf6b8AEib4n9U/rd/A0DaFv+z8r8HwNehpXzxnyk/AApX/mA7uvwASOniP1v+6qs/AIp/qfwAAFB6vp9RfgCkZPGPlh8AANoU/6PyHwXgr0JIqeKfLT8AAJQ62I4cfbqMPwCEF/9s+bus/gAEF/9K+QEAoMx8f1f5AZASxb9afgAAKFv8EeXvNP4AEFT8meUHQLY52M4sPwAAlCv+yPJ3G38AaF780eUHAIBt5/tV5QdA8bcr/pXv9ySt/gA0LP6s8gMQCGD3+f6u0afr+ANAs+LPKj8AIQAqF39m+buOPwAUnO9XlB+ApgA6FH9V+QEoDKBL8e8of+fVPw5Ap+LfVX4AigOofrDdsfwAFADQtfh3lh+AggA6F//u8ncff9oB6Fr6ncoPwKYAUssPAACnR5/qB96Z5U8Yf6JHIJ/yAuAQHPrNTuOPzwFKgFhV/pTV3yfBG2NYWX4AfBmu7N/sNP4AUBrD6vID4DfCloHYofxJ4w8AG2HYpfwAAHA7ht3LDwAAt4BYXf601R+ADTGsLD8AACwHsdvqDwAAMd9WBQCAbUAYfwCIh2D1BwACAACAwPgDQDACAACwCxh/AIDA6g8ABAAAAIHxBwCHYgAAsAsYfwCAwOoPAAQAAACB8QcACAAAwDtDxh8A7AJWfwAgAAAACIw/AEAAAAAOxcoPQPQuAAAAsQiMPwBEI1B+AKIRAABA9B/cAgAACAAAAADlBwACAADIRgAAALEI3B8AohG4NwAAAAAAiQjcEwBEABAAABAAABAAABAAPgcAgSSUHwABAACJBvB2ASCR8/+/CwAB4IP/DIFULv8pAHYBiZj/AZB4AMYgiR1/7AISv/oDIPEAIJDo8gMgAFz8wSK7l/9DAM/uAhBIxXd+Pi2/XUCiV3+7gESv/kd3AQikSvkPATAKSeToYxSS6NHHKCTxow8EovwQiPI/BwAC2bH8QwGcQQCCzCr+7eWHQOLLfwUBCDKi+MvL/ywCu4HcverfVv6rCECQGX15rLiuvjAYZEQ3HiuvUS8WBqU/04PHLtfIGwBFTtnLF/8sgqM3R/rmaG8eu1+zVwrJK32J4l9FAIaityj/DAiSmUeXy8OUyOLDIEoPgyg9FMq+3/UXYEW9CSzSMKUAAAAASUVORK5CYII="
    public static let icon512PNGBase64 = "iVBORw0KGgoAAAANSUhEUgAAAgAAAAIACAYAAAD0eNT6AAAQ2ElEQVR42u3cQY4cRRRF0VqBvQskWApbYfGMEEMjI1ligCxwZ2XG//ekdKbIVLf73Yiq9uvlOf75/PnTF4BJ/OT2eAw8gEDwePzFBxAFHoMPgCDwGHwABIHH6AMgBjxGHwAx4DH6AIgBj9EHQAx4DD8AQsBj+AGEgMdj+AGEgMfwAyAEPIYfACHgMfxn+eXnnwCOJAQ8ht/AA4wNBItp+I09QDgKLKjxN/gA0SCwpIbf6AOEY8CyGn+jDxCNAQtr+I0+QDgGLK7x9xcRIBoDltfw+8QsQPhnoyWOjL+RB/DzUwRExt/YA/j5KgIMv8EH8HNXCBh/ow/g57AIGD/+Rh9gdwyIAOP/lm8uf1EB/LwWAQPG3/ADCAERYPwNP0AwBERAZPyNPoAYuPvnu2UffOr3lwtgfwi4DXDqN/wAQkAEGH8ARIAIWD/+/tIACAERMDAADD8Ap++D8Tf+AIgA43/3F9VfBgAhIAKMPwAiQARsHX/f9ACctiPG3/gDIAKMvyt/AEpvCRh/p34AorcBAsD4AxCMAONv/AEQAcbf+AMgArzvb/wBOC4C8p8HMP4AiIBYABh/AERALAKMPwAiIBgBxh8AEXD9Rhl/4w+ACDD+ACACQgHgGw+ASRGwMgCMPwAiIBYBxh8AghFg/AHg/j1z+gcAtwBO/wDgFsD4A4AImBgAvpEA2BoB4wLA6R8AgrcAxh8Aztk7V/8A4K0Ap38AcAvg9A8AbgFOPf37RgFABBwUAE7/ABC8BTD+ABC7BfDBPwAIfiDQ6R8AYrcAxh8AghEgAABAAFz+P+kbAQARcFgAOP0DQPAWwOkfAIK3AE7/ADD3FsD1PwB4G8DpHwDcAggAABAAPvwHANEPAzr9A0DwFsDpHwD23AK4/gcAbwO4/gcAbwO4/geA7tsAAgAAYgHg+h8Agm8DOP0DQPAWQAAAgABw/Q8Ai94GcPoHALcAAgAABIAAAAAB4P1/AFj8OQCnfwDYfwvg+h8A6m8DCAAAEAACAAAEgA8AAsDKDwI6/QNA8IOAAgAABIAAAAABIAAAYF0A+A0AAAj+JoAAAAABIAAAQAAYfwBY+TkAAQAAAkAAAIAAEAAAIAAEAAAIAAEAAAJAAACAAPBFAwABAAAIAABAAAAAAgAAEAAAIAAEAAAIAAEAAAJAAACAABAAACAABAAACAABAAACQAAAgAAQAAAgAAQAAAgAAQAAAkAAAIAA8EUDAAEAAAgAAEAAAPBef/7x+7/y2ggAAQAQGn4RIAAEAEB0+EWAABAAANHhFwECQAAARIdfBAgAAQAQHX4BIAAEAEBs9AWAABAAANHhFwACQAAABIdfAAgAAQAQHH4BIAAEAEBw+I2/ABAAALHhFwACQAAABIdfAAgAAQAQG33jLwAEAEBw+AWAABAAAMHhFwACQAAABIff+AsAAQAQG34BIAAEAEBw+AWAABAAAMHhFwACQAAADP/9feMvAAQAQGD4r/rz+HoKAAEAMGz4BYAAEAAAweH/6J/P11YACACAgcMvAASAAAAIDr/rfwEgAABiwy8ABIAAAFjyq3x3/vl97QWAAAAM/0O+/Pbr3574f/A9IAAEAGD4Hxr+j4y/ABAAAgBg4PB/dPxd/wsAAQAwbPifHH8BIAAEAGD4Hxj+K8ZfAAgAAQAwaPivGv+v/x3jLwAEAGD0D/lVvu8N/5XjLwAEgAAADP/ho39lAHx0/AWAABAAgOG/cfivHH8BIAAEAGD4Bwz/1ePv+l8ACADA8B8+/CeNvwAQAAIAMPw3DP87xl8ACAABABj9g4f/XePv+l8ACADA8B84+u8efwEgAAQAYPgPHP5Tx18ACAABABj+Nw3/u8dfAAgAAQAY/sOG/+p/5c/1PwIAMPyHD//p4y8ABIAAAAz/0PEXAAJAAABG/5Dhv3P8Xf8LAAEAGP6HR//OD/05/SMAAMN/0PDfOf4CAAEAGP4Dhv/u8Xf9jwAADP/Dw//E+AsABABg+B8c/mnjLwAEgAAADP/Q8RcACADAr/IFx9/1PwIAcNo3/gJAAAgAwPBvH38BgAAADP/A8X8yAHxfCwABABj+oeMvABAAgOE3/gJAAAgAwPBvH38BgAAA/Cpf6EN/rv8RAIDTvvEXAAgAwPBXxl8AIAAAwx8cf9f/CADA8Bt/AYAAAAz/9vEXAAgAwCf6g+Pv+h8BABj+4PgLAAQAYPSNvwBAAIDhN/yb/pU/AYAAAAy/8Xf9jwAAw2/4jb8AQACA4Tf8ifEXAAgAMPqGP/ShP9f/CAAw/Ebf+AsABAAYfsNfGX8BgAAAw2/4g+Pv+h8BAIbf8AfHXwAgAMDwG37jLwAQAGD4Df/28RcACAAw+oY/OP6u/xEAYPiNvvEXAAgAMPyGf9O/8icAEABg+A2/8Xf9jwAAw2/4q+MvABAAYPgNv/EXAAgAMPxs/dCfAEAAgNE3/OHxd/2PAACnfYy/AEAAgOFn+/gLAAQAGH6C4+/6HwEAhh/jLwAQAGD42T7+AgABAIaf4Pi7/kcAgF/lIzj+AgABAE77LP5X/lz/IwDA8GP8BQACAAw/1fF3/Y8AAMOP8RcACAAw/AJg+/gLAAQA+EQ/wfF3/Y8AAKd9guMvABAAYPiNv/EXAAgADL/hN/7bx18AIAAw/Ibf+AfH3/U/AgDDb/iNv/EXAAgADL/hN/7bx18AIAAw+obf+AfH3/U/AgDDb/SNv9O/AEAAYPgNv/F3+hcACAAMv+E3/uvG3/U/AgDDb/iNf3D8BQACAMNv+AWA8RcACAAMv+E3/tvHXwAgADD6ht/4B8ff9T8CAMNv9I2/8RcACAAMv+E3/tvHXwAgAHzRDL/hN/7B8Xf9jwDwRTP8ht/4B8dfACAAfNEMv+E3/sZfACAAMPwY/8JrJAAQAL5ofpXPYBp/AWD8EQA0xt9QGn/jLwAQAITG30ga//r4CwAEgABIjb+BNP7G3/U/AkAAhMbfOAoA4+/0jwAQAKEAMIrG3/gLAASAAPDev6E0/sbf9T8CQAD4tT/Dafw/ZV83AYAAEADZABADxt/4CwAEgC9aPAAEgfEXAAIAAYAIEAPGXwAYfwQAIkAQGH/jLwAQAIgAMWD8BQAIAESAIPCv/Ln+BwGAIBADxt/pHwEgABADgsD4CwAEgABAEIgB4+/6HwEgABADgsCH/gQAAkAAIAjEgPF3/Y8AEACIgW4QGH8BgAAQAAiCWAwYf9f/CAABgBiIBYHxd/pHAAgABEEsBoy/AEAACADEQCwIjL/rfwSAAEAMxGLA+AsABIAAQBDEYsD4u/5HAAgAxEAsCPwrfwIAASAAEASxGDD+rv8RAAIAMRALAuPv9I8AEAAIglgMGH8BgAAQAIiBYBAYf9f/CAABALHbAePv9I8AEAAQux0w/gIAASAAIBYExt/1PwJAAIDbAeMvABAAAgCqQWD8Xf8jAAQARGPA+AsABIAAgGgQGH/X/wgAAQDRGDD+Tv8IAAEA0SAQAAIAASAAIBoDxtv1PwJAAEAwBoy3AEAACACIBoEBd/2PABAAEI0BQy4AEAACAKJBYMxd/yMABABEY8CgO/0jAAQARIPAsAsABIAAgGAIGHbX/wgAAQAiAKd/BIAAABGAAEAACAAQAQLA+CMABACIAAEgABAAAgAEgPEXAAgAAQAiQAAIAASAAAAR4PofBAAgApz+QQAAIkAAgAAATgqAegQYfwSAAAC3AAJAACAABACIAOMvABAAAgBEgAAQAAgAAQAiwPU/CAABACLA6R8EACAABAAIAEAEuP4HAQCIAKd/EACACBAAIAAAEeD6HwEgAIADAmBbBAgABIAAABEQCwDX/wgAAQAiIBgBAgABIABABAQjwPgjAAQAiIBYBDj9IwAEAIiAYAQIAASAAAABIACMPwJAAIAI2B4BTv8IAAEABCNAACAABAAQjADjjwAQAEAwAgQAAkAAAG8IgJMjwPU/AkAAAMFbAAGAABAAQDACjD8CQAAAsQhw+kcACAAgGAECAAEgAIBgBBh/BIAAAASAAEAACABgewS4/kcACAAgGAECAAEgAIBgBBh/BIAAAGIR4PSPABAAwCEBcGcECAAEgAAAgrcAxh8BIACAWAQ4/SMABAAQjAABgAAQAEAwAow/AkAAAMEIEAAIAAEAxALA9T8CQAAAwQgQAAgAAQAEI8D4IwAEABCLAKd/BIAAAIIRIAAQAAIAGBoAH4kA448AEABA8BZAACAABAAQiwDX/wgAAQAEI0AAIAAEABCMAOOPABAAQCwCnP4RAAIAEAACAAEgAIBCBBh/BIAAAGIR4PSPABAAQDACBAACQAAAwQgw/ggAAQBEAuCfESAAEAACAIjdArj+RwAIACB6EyAAEAACABABxh8BIAAAESAAEAACABABAgABIACAZgB4zREAAgAIRoDXGwEgAIBgBHitEQACAAhGgNcZASAAgFgEeH0RAAIAEAAgAAQAUIgAry0CQAAAsQjwmiIABAAQjACvJwJAAADBCPBaIgAEABCLAK8hAkAAAAIABIAAAAoR4PVDAAgAIBgBXjsEgAAAYhHgNUMACAAgFgFeKwSAAABiEeA1QgAIACAWAV4bBIAAAAABIAAAQAAIAAAQAAIAAASAAAAAASAAAEAACAAAEAACAAAEAAAgAAAAAQAATAoAEQAAM8dfAACAABAAAJAJgK+PAACA0Pv/3x4BAAACQAAAgAAQAAAgAP7HH0wEAMB5G/vhAHALAABDfwNAAACAABAAAFAJAB8EBIDYBwB9EBAAgh8A9DYAAESv/wUAAAgAAQAAlQDwOQAAiL3/7xYAAKKnfwEAAALA2wAAsOj6/7sB4BYAAGKnfwEAAALA2wAAULn+/2gAuAUAgDP38/VfHgEAAKHrf28DAEDw+t/bAAAQvf53CwAAwdO/AAAAASACAGDo+P9QALgFAIDY6d+HAQEg9uE/bwMAQPj63y0AAARP/24BACB6+hcAABANABEAAMHxvysARAAAxv+wAHALAACx0/9VASACADD+79/A1zseAQAAodO/WwAAiJ7+fSAQACIf/HMLAABO/24BAKB4+r/7FkAEAGD8DwoAbwUAQOjq3y0AAIRP/yIAAKLjf1UAiAAAjP+wAHALAACx079bAACInv5FAABEx18EAGD8o+P/RACIAACmjP/qABABABj/4PiLAACMf3T8rwwAEQCA8R8UACIAAOMfHH8RAIDxj47/1QEgAgAojv/IAHjyFkAEALBhf16THxEAgPGPjb8IAMD4R8f/6c8DiAAApu3Ma9Pz9BdHCAAwYVteG5+NlQaAU7/xFwEAGH/jf3IECAEATtmOV+kRAQAY/9j4nxYBQgDA8Bt/EQCA8Tf+EwNACABw+h68PGdGgBAA6A6/8RcB/gIBGH/jPzkChACA4X/6Z72lH3obIAQAdg6/U7/bADEAEBp9p34RIAQAYsNv/OMRIAQADL/xD0fAld9YYgCg/bPZcg+MgKu/2cQAQOvnsMUWAWIAIPZz11ILAUEAEPr5apmXRsBd36yiADD2835+WuRIBNz5jSwOACN/9s9GSywEADD8nlIEiAGA1k2oxRUCYgAg9PanhRUBYgAg9pknyyoExABA6IPOllQECAKA2G82WVAhIAoAQr/GbDGFgEAACP07JRZSCAAQYhGFAACG3yMEADD8HiEAgOH3CAEADL9HCABg+D1iAACj7xEDABh9jxgAwOh7xAAARt8jCAAw+B5BAGDwPR5RAGDsPR6BAGDgPT/0/AU5SP7QwQdr3AAAAABJRU5ErkJggg=="
    public static let icon192PNG = Data(base64Encoded: icon192PNGBase64) ?? Data()
    public static let icon512PNG = Data(base64Encoded: icon512PNGBase64) ?? Data()

    public static let manifestJSON = ##"""
    {
      "name": "Glide Remote",
      "short_name": "Glide",
      "start_url": "/",
      "display": "standalone",
      "background_color": "#0f0f0e",
      "theme_color": "#0f0f0e",
      "icons": [
        { "src": "/icon-192.png", "sizes": "192x192", "type": "image/png", "purpose": "any maskable" },
        { "src": "/icon-512.png", "sizes": "512x512", "type": "image/png", "purpose": "any maskable" },
        { "src": "/icon.svg", "sizes": "any", "type": "image/svg+xml", "purpose": "any maskable" }
      ]
    }
    """##

    public static let indexHTML = ##"""
    <!doctype html>
    <html lang="en">
    <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover">
      <meta name="apple-mobile-web-app-capable" content="yes">
      <meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">
      <meta name="apple-mobile-web-app-title" content="Glide">
      <meta name="theme-color" content="#0f0f0e">
      <link rel="manifest" href="/manifest.webmanifest">
      <link rel="apple-touch-icon" href="/icon-192.png">
      <link rel="icon" href="/icon.svg" type="image/svg+xml">
      <title>Glide Remote</title>
      <style>
        :root {
          --bg: #0f0f0e;
          --surface: #191816;
          --surface2: #24221f;
          --border: rgba(247,245,239,0.10);
          --paper: #f7f5ef;
          --muted: #a8a298;
          --coral: #ff6b4a;
          --mint: #34d399;
          --amber: #fbbf24;
          --danger: #ef4444;
          --safe-top: env(safe-area-inset-top, 0px);
          --safe-bot: env(safe-area-inset-bottom, 0px);
          --safe-left: env(safe-area-inset-left, 0px);
          --safe-right: env(safe-area-inset-right, 0px);
          /* Emil Kowalski custom easing curves */
          --ease-out: cubic-bezier(0.23, 1, 0.32, 1);
          --ease-in-out: cubic-bezier(0.77, 0, 0.175, 1);
          --ease-drawer: cubic-bezier(0.32, 0.72, 0, 1);
        }
        * { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
        html, body {
          margin: 0; padding: 0; width: 100%; height: 100%; overflow: hidden;
          background: var(--bg); color: var(--paper);
          font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", system-ui, sans-serif;
          -webkit-font-smoothing: antialiased;
          touch-action: none;
        }
        .hidden { display: none !important; }

        /* Pairing View */
        #pair-view {
          position: fixed; inset: 0; display: flex; align-items: center; justify-content: center;
          padding: 24px;
          background: radial-gradient(circle at 50% 25%, #211e1a 0%, #0f0f0e 70%);
        }
        .pair-card {
          width: 100%; max-width: 360px; background: var(--surface);
          border: 1px solid var(--border); border-radius: 24px; padding: 28px 24px;
          box-shadow: 0 24px 60px rgba(0,0,0,0.55); text-align: center;
        }
        .pair-card img { width: 56px; height: 56px; margin-bottom: 14px; }
        .pair-card h1 { margin: 0 0 6px; font-size: 22px; font-weight: 700; letter-spacing: -0.02em; }
        .pair-card p { margin: 0 0 20px; font-size: 13px; color: var(--muted); line-height: 1.45; }
        .pair-input {
          width: 100%; padding: 14px 16px; border-radius: 14px;
          background: var(--bg); border: 1px solid var(--border); color: var(--paper);
          font-family: ui-monospace, "SF Mono", Menlo, monospace; font-size: 18px;
          letter-spacing: 0.12em; text-align: center; text-transform: uppercase; outline: none;
        }
        .pair-input:focus { border-color: var(--coral); }
        .btn-primary {
          width: 100%; margin-top: 12px; padding: 14px; border: 0; border-radius: 14px;
          background: var(--coral); color: #0f0f0e; font-size: 15px; font-weight: 700;
          cursor: pointer; transition: transform 150ms var(--ease-out), opacity 150ms ease;
        }
        .btn-primary:active { transform: scale(0.97); }
        .pair-card {
          transition: transform 240ms var(--ease-out), opacity 200ms ease;
          @starting-style { opacity: 0; transform: scale(0.96) translateY(8px); }
        }
        .pair-err { margin-top: 12px; font-size: 12px; color: var(--danger); min-height: 16px; }
        .pair-hint { margin-top: 16px; font-size: 11px; color: var(--muted); font-family: ui-monospace, monospace; }

        /* App Shell */
        #app {
          position: fixed; inset: 0; display: flex; flex-direction: column;
        }
        header {
          display: flex; align-items: center; gap: 6px; flex-wrap: wrap;
          padding: calc(var(--safe-top) + 6px) max(10px, var(--safe-right)) 6px max(10px, var(--safe-left));
          background: rgba(25,24,22,0.92); backdrop-filter: blur(18px); -webkit-backdrop-filter: blur(18px);
          border-bottom: 1px solid var(--border); z-index: 20;
        }
        .dot { width: 8px; height: 8px; border-radius: 50%; background: var(--amber); flex: 0 0 auto; }
        .dot.ok { background: var(--mint); }
        .dot.err { background: var(--danger); }
        .meta { min-width: 0; flex: 1; }
        .meta-title { font-size: 13px; font-weight: 600; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
        .meta-sub { font-size: 10px; color: var(--muted); font-family: ui-monospace, monospace; font-variant-numeric: tabular-nums; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
        .seg {
          order: 10; width: 100%; display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 2px;
          background: var(--bg); border: 1px solid var(--border); border-radius: 11px; padding: 2px; flex-shrink: 0;
        }
        .seg button {
          border: 0; background: transparent; color: var(--muted); font-size: 12px; font-weight: 600;
          min-height: 44px; padding: 0 4px; border-radius: 9px; cursor: pointer; white-space: nowrap;
          transition: transform 140ms var(--ease-out), background-color 160ms ease, color 160ms ease;
        }
        .seg button:active { transform: scale(0.96); }
        .seg button.active { background: var(--surface2); color: var(--paper); }
        .seg button:focus-visible { outline: 2px solid var(--coral); outline-offset: -2px; }
        @media (min-width: 600px) {
          header { flex-wrap: nowrap; padding: calc(var(--safe-top) + 8px) max(12px, var(--safe-right)) 8px max(12px, var(--safe-left)); }
          .seg { order: 0; width: auto; display: flex; gap: 2px; }
          .seg button { min-height: 36px; padding: 5px 12px; font-size: 11px; }
        }
        .icon-btn {
          border: 1px solid var(--border); background: var(--surface2); color: var(--paper);
          width: 38px; height: 38px; border-radius: 10px; font-size: 13px; font-weight: 700;
          display: inline-flex; align-items: center; justify-content: center; cursor: pointer; flex: 0 0 auto;
          transition: transform 140ms var(--ease-out), border-color 160ms ease, color 160ms ease;
        }
        .icon-btn:active { transform: scale(0.95); }
        .icon-btn.on { border-color: var(--amber); color: var(--amber); }
        .icon-btn.awake { border-color: var(--mint); color: var(--mint); }

        /* Power / Caveat Banner */
        #banner {
          padding: 10px 14px; background: rgba(251,191,36,0.12);
          border-bottom: 1px solid rgba(251,191,36,0.28);
          display: flex; flex-direction: column; gap: 6px; z-index: 15;
        }
        #banner.locked { background: rgba(239,68,68,0.14); border-bottom-color: rgba(239,68,68,0.32); }
        .banner-row { display: flex; align-items: center; justify-content: space-between; gap: 8px; }
        .banner-msg { font-size: 12px; font-weight: 600; color: var(--paper); }
        .banner-actions { display: flex; gap: 6px; flex: 0 0 auto; }
        .chip-btn {
          border: 1px solid var(--border); background: var(--surface); color: var(--paper);
          padding: 5px 10px; border-radius: 8px; font-size: 11px; font-weight: 600; text-decoration: none; cursor: pointer;
          transition: transform 140ms var(--ease-out);
        }
        .chip-btn:active { transform: scale(0.96); }
        .chip-btn.accent { background: var(--coral); color: #0f0f0e; border-color: transparent; }
        .banner-hints { font-size: 11px; color: var(--muted); line-height: 1.4; }

        /* Main Stage */
        main { position: relative; flex: 1; overflow: hidden; background: #0a0a09; }
        #canvas-wrap {
          position: absolute; inset: 0; display: flex; align-items: center; justify-content: center;
          overflow: hidden; touch-action: none;
        }
        #stage-inner {
          position: relative; transform-origin: center center; will-change: transform;
        }
        #mirror {
          display: block; max-width: 100vw; max-height: 100%; background: #141312;
          border-radius: 6px; box-shadow: 0 12px 40px rgba(0,0,0,0.6);
        }
        .ripple {
          position: fixed; width: 32px; height: 32px; margin: -16px 0 0 -16px; border-radius: 50%;
          border: 2.5px solid var(--coral); pointer-events: none; z-index: 40;
          animation: ripple-out .34s ease-out forwards;
        }
        @keyframes ripple-out {
          from { transform: scale(0.35); opacity: 0.95; }
          to { transform: scale(1.6); opacity: 0; }
        }
        #empty-canvas {
          position: absolute; inset: 0; display: flex; flex-direction: column;
          align-items: center; justify-content: center; color: var(--muted); font-size: 13px; gap: 6px;
          pointer-events: none; text-align: center; padding: 0 20px;
        }
        #resume-feed-btn { pointer-events: auto; margin-top: 6px; padding: 8px 14px; font-size: 12px; border-radius: 10px; }
        #zoom-reset {
          position: absolute; top: 10px; right: 10px; z-index: 12;
          background: rgba(15,15,14,0.82); color: var(--paper); border: 1px solid var(--border);
          border-radius: 999px; padding: 5px 10px; font-size: 11px; font-weight: 600; cursor: pointer;
        }

        /* Toast (compact top-edge pill below header/tabs — never blocks bottom buttons or taps) */
        #toast {
          position: fixed; top: calc(var(--top-chrome-h, 114px) + 8px); left: 50%;
          width: fit-content; max-width: calc(100% - 24px);
          background: rgba(15,15,14,0.92); border: 1px solid var(--border);
          backdrop-filter: blur(16px); -webkit-backdrop-filter: blur(16px); border-radius: 999px; padding: 7px 14px;
          font-size: 12px; display: flex; justify-content: center; align-items: center; gap: 8px;
          z-index: 25; pointer-events: none; opacity: 1; transform: translateX(-50%) translateY(0) scale(1);
          box-shadow: 0 8px 24px rgba(0,0,0,0.42);
          transition: transform 220ms var(--ease-out), opacity 180ms ease, visibility 180ms ease;
        }
        #toast.is-hidden { opacity: 0; visibility: hidden; transform: translateX(-50%) translateY(-10px) scale(0.96); }
        body.deck-docked #toast { top: calc(var(--safe-top) + 10px); }
        .toast-main { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; transition: filter 160ms ease, opacity 160ms ease; }
        .toast-main.swapping { filter: blur(2px); opacity: 0.65; }
        .toast-badge { font-family: ui-monospace, monospace; font-variant-numeric: tabular-nums; font-size: 10px; color: var(--amber); flex: 0 0 auto; }
        .toast-action {
          pointer-events: auto; border: 1px solid rgba(255,107,74,0.55); background: rgba(255,107,74,0.18);
          color: var(--coral); border-radius: 999px; padding: 3px 9px; font-size: 11px; font-weight: 700;
          cursor: pointer; flex: 0 0 auto; white-space: nowrap;
        }
        .toast-action:active { transform: scale(0.94); }

        /* Bottom Dock & Continuous Dictation Strip */
        #dictate-strip {
          background: rgba(25,24,22,0.96);
          border-top: 1px solid var(--border);
          padding: 8px 12px;
          display: flex; flex-direction: column; gap: 6px;
          flex-shrink: 0; z-index: 19;
        }
        #dictate-strip.hidden { display: none; }
        .dictate-hdr {
          display: flex; align-items: center; gap: 8px; min-height: 28px;
        }
        .dictate-dot {
          width: 8px; height: 8px; border-radius: 50%; background: var(--muted); flex: 0 0 auto;
        }
        .dictate-dot.live { background: var(--danger); animation: pulse-rec 1.1s infinite; }
        .dictate-dot.reconn { background: var(--amber); animation: pulse-rec 0.9s infinite; }
        .dictate-dot.done { background: var(--mint); }
        @keyframes pulse-rec {
          0%,100% { opacity: 1; transform: scale(1); }
          50% { opacity: 0.45; transform: scale(0.88); }
        }
        .dictate-status { font-size: 11px; font-weight: 700; color: var(--paper); letter-spacing: 0.01em; }
        .dictate-timer {
          font-family: ui-monospace, "SF Mono", Menlo, monospace;
          font-variant-numeric: tabular-nums;
          font-size: 11px; font-weight: 600; color: var(--coral);
        }
        .dictate-sync {
          font-family: ui-monospace, "SF Mono", Menlo, monospace;
          font-size: 10px; font-weight: 600; color: var(--muted);
          padding: 1px 6px; border-radius: 999px;
          border: 1px solid transparent;
          white-space: nowrap;
        }
        .dictate-sync.synced { color: var(--mint); border-color: rgba(52,211,153,0.3); background: rgba(52,211,153,0.1); }
        .dictate-sync.warn { color: var(--amber); border-color: rgba(251,191,36,0.35); background: rgba(251,191,36,0.12); }
        .dictate-sync:empty { display: none; }
        .dictate-actions { margin-left: auto; display: flex; align-items: center; gap: 6px; }
        .dictate-act {
          min-width: 28px; height: 28px; padding: 0 9px; border-radius: 8px;
          border: 1px solid var(--border); background: var(--surface2); color: var(--paper);
          font-size: 12px; font-weight: 700; cursor: pointer;
          display: inline-flex; align-items: center; justify-content: center;
          transition: transform 140ms var(--ease-out), background-color 140ms ease;
        }
        .dictate-act:active { transform: scale(0.95); }
        .dictate-act.stop {
          background: rgba(239,68,68,0.18); color: var(--danger); border-color: rgba(239,68,68,0.4);
        }
        .dictate-body {
          max-height: 110px; overflow-y: auto; -webkit-overflow-scrolling: touch;
          touch-action: pan-y;
          font-size: 13px; line-height: 1.45; color: var(--paper);
          overflow-wrap: anywhere; word-break: break-word;
          padding-right: 2px;
        }
        #dictate-strip.collapsed .dictate-body { display: none; }
        .dictate-committed { color: var(--paper); }
        .dictate-partial { color: var(--muted); font-style: italic; }
        .dictate-partial:not(:empty)::before { content: " "; }
        .dictate-body-empty { color: var(--muted); font-style: italic; font-size: 12px; }

        footer {
          display: flex; align-items: center; gap: 8px;
          padding: 10px max(12px, var(--safe-right)) calc(var(--safe-bot) + 10px) max(12px, var(--safe-left));
          background: rgba(25,24,22,0.94); backdrop-filter: blur(18px);
          border-top: 1px solid var(--border); z-index: 20;
        }
        #cmd-input {
          flex: 1; min-width: 0; background: var(--bg); border: 1px solid var(--border);
          color: var(--paper); border-radius: 14px; padding: 11px 14px; font-size: 15px; outline: none;
        }
        #cmd-input:focus { border-color: var(--coral); }
        .dock-btn {
          height: 44px; min-width: 44px; padding: 0 12px; border-radius: 14px; border: 1px solid var(--border);
          background: var(--surface2); color: var(--paper); font-size: 13px; font-weight: 700;
          display: inline-flex; align-items: center; justify-content: center; cursor: pointer;
          user-select: none; -webkit-user-select: none; flex: 0 0 auto;
          font-variant-numeric: tabular-nums; white-space: nowrap;
          transition: transform 140ms var(--ease-out), background-color 160ms ease;
        }
        .dock-btn:active { transform: scale(0.95); }
        #ptt-btn { background: var(--paper); color: #0f0f0e; border-color: transparent; min-width: 68px; }
        #ptt-btn.rec { background: var(--coral); color: #0f0f0e; animation: pulse 1s infinite; }
        #ptt-btn.rec.locked { background: var(--danger); color: var(--paper); box-shadow: 0 0 0 2px rgba(239,68,68,0.45); }
        @keyframes pulse { 0%,100% { box-shadow: 0 0 0 0 rgba(255,107,74,0.55); } 50% { box-shadow: 0 0 0 10px rgba(255,107,74,0); } }
        #stop-btn { background: rgba(239,68,68,0.16); color: var(--danger); border-color: rgba(239,68,68,0.35); }

        /* Deck Tab — Adaptive 24-slot grid, hardware keycaps, docked OLED mode */
        #deck-wrap {
          position: absolute; inset: 0; display: flex; flex-direction: column;
          background: var(--bg);
          padding-left: var(--safe-left); padding-right: var(--safe-right);
          overflow: hidden;
          transition: filter 400ms ease, opacity 400ms ease;
        }
        body.deck-docked header,
        body.deck-docked #android-bar,
        body.deck-docked footer,
        body.deck-docked #mac-dock,
        body.deck-docked #banner,
        body.deck-docked #secure-warn {
          display: none !important;
        }
        body.deck-docked #deck-wrap {
          padding-top: var(--safe-top);
          padding-bottom: var(--safe-bot);
        }
        body.deck-dim-idle #deck-wrap { filter: brightness(0.28); opacity: 0.55; }
        body.deck-dim-restore #deck-wrap { transition: filter 80ms ease, opacity 80ms ease; }
        body.deck-black,
        body.deck-black main,
        body.deck-black #deck-wrap { background: #000000 !important; }
        body.deck-black .deck-tile { background: #040404; border-color: rgba(247,245,239,0.06); box-shadow: none; }
        body.deck-black .deck-cap { background: #0b0b0a; border-color: rgba(247,245,239,0.08); box-shadow: none; }

        @media (orientation: landscape) and (max-height: 500px) {
          body[data-tier="deck"]:not(.deck-show-chrome) #android-bar,
          body[data-tier="deck"]:not(.deck-show-chrome) footer {
            display: none !important;
          }
          body[data-tier="deck"]:not(.deck-docked) #deck-chrome-btn { display: inline-flex !important; }
        }

        #deck-bar {
          height: 44px; flex: 0 0 44px;
          display: flex; align-items: center; gap: 6px;
          padding: 0 10px;
          background: rgba(25,24,22,0.86); border-bottom: 1px solid var(--border);
          z-index: 6;
        }
        #deck-pages {
          flex: 1; min-width: 0; display: flex; align-items: center; gap: 6px;
          overflow-x: auto; scroll-snap-type: x proximity; scrollbar-width: none;
          -webkit-overflow-scrolling: touch; padding: 4px 0;
        }
        #deck-pages::-webkit-scrollbar { display: none; }
        .deck-page-pill {
          height: 32px; padding: 0 11px; border-radius: 999px;
          border: 1px solid var(--border); background: var(--bg); color: var(--muted);
          font-size: 12px; font-weight: 600; white-space: nowrap; flex: 0 0 auto;
          scroll-snap-align: start; cursor: pointer;
          display: inline-flex; align-items: center; gap: 5px;
          transition: background-color 140ms ease, color 140ms ease, border-color 140ms ease, transform 120ms var(--ease-out);
        }
        .deck-page-pill:active { transform: scale(0.95); }
        .deck-page-pill.active {
          background: var(--surface2); color: var(--paper); border-color: rgba(255,107,74,0.52);
        }
        .deck-page-pill svg { width: 13px; height: 13px; flex-shrink: 0; }
        #deck-bar-actions { display: flex; align-items: center; gap: 5px; flex: 0 0 auto; }
        #deck-sync {
          font-size: 10px; font-weight: 700; font-family: ui-monospace, "SF Mono", Menlo, monospace;
          color: var(--mint); background: rgba(52,211,153,0.10); border: 1px solid rgba(52,211,153,0.30);
          border-radius: 999px; padding: 3px 7px; white-space: nowrap;
        }
        #deck-sync.syncing { color: var(--amber); background: rgba(251,191,36,0.10); border-color: rgba(251,191,36,0.34); }
        #deck-sync.offline { color: var(--danger); background: rgba(239,68,68,0.12); border-color: rgba(239,68,68,0.36); }
        #deck-sync.conflict { color: var(--danger); background: rgba(239,68,68,0.18); border-color: rgba(239,68,68,0.58); cursor: pointer; }
        #deck-sync.cached { color: var(--muted); background: var(--bg); border-color: var(--border); }
        @media (max-width: 520px) {
          #deck-sync:not(.syncing):not(.offline):not(.conflict) {
            width: 10px; height: 10px; padding: 0; font-size: 0; border-radius: 999px;
            background: var(--mint); border-color: transparent; box-shadow: 0 0 6px rgba(52,211,153,0.45);
          }
          #deck-sync.cached:not(.syncing):not(.offline):not(.conflict) {
            background: var(--muted); box-shadow: none;
          }
          .deck-page-pill { padding: 0 9px; font-size: 11px; }
        }
        body.deck-docked #deck-edit-btn,
        body.deck-docked #deck-fullscreen-btn { display: none !important; }
        body.deck-docked #deck-bar { padding-right: calc(var(--safe-right) + 48px); }
        body.deck-editing .deck-dial-wrap,
        body.deck-editing .deck-dial-svg { margin-right: 22px; }
        body.deck-editing #deck-edit-btn { border-color: var(--coral); color: var(--coral); background: rgba(255,107,74,0.14); }
        #deck-edit-bar {
          min-height: 40px; flex: 0 0 auto;
          display: flex; align-items: center; gap: 6px; padding: 4px 10px;
          background: rgba(255,107,74,0.14); border-bottom: 1px solid rgba(255,107,74,0.42);
          overflow-x: auto; scrollbar-width: none; z-index: 6;
        }
        #deck-edit-bar::-webkit-scrollbar { display: none; }
        #deck-edit-label {
          font-size: 11px; font-weight: 700; color: var(--coral); white-space: nowrap;
          overflow: hidden; text-overflow: ellipsis; flex: 1; min-width: 64px;
        }
        .deck-edit-pill {
          height: 30px; padding: 0 10px; border-radius: 8px;
          border: 1px solid rgba(247,245,239,0.16); background: var(--surface2); color: var(--paper);
          font-size: 11px; font-weight: 700; white-space: nowrap; cursor: pointer; flex: 0 0 auto;
        }
        .deck-edit-pill:active { transform: scale(0.95); }
        .deck-edit-pill:disabled { opacity: 0.42; cursor: not-allowed; }
        .deck-edit-pill.primary { background: var(--coral); color: #0f0f0e; border-color: transparent; }
        .deck-edit-pill.danger { color: var(--danger); border-color: rgba(239,68,68,0.45); background: rgba(239,68,68,0.12); }
        #deck-sel-bar {
          display: flex; align-items: center; gap: 5px; flex-wrap: wrap;
          padding: 6px 10px; background: rgba(25,24,22,0.96);
          border-bottom: 1px solid rgba(255,107,74,0.34); z-index: 6; flex: 0 0 auto;
        }
        .deck-sel-title {
          font-size: 11px; font-weight: 700; color: var(--paper); margin-right: 4px;
          max-width: 110px; overflow: hidden; text-overflow: ellipsis; white-space: nowrap;
        }
        .deck-span-seg {
          display: inline-flex; background: var(--bg); border: 1px solid var(--border);
          border-radius: 8px; padding: 2px; gap: 2px; margin-left: auto;
        }
        .deck-span-seg button {
          height: 24px; padding: 0 6px; border: 0; border-radius: 6px;
          background: transparent; color: var(--muted); font-size: 10px; font-weight: 700; cursor: pointer;
          font-family: ui-monospace, monospace;
        }
        .deck-span-seg button.active { background: var(--coral); color: #0f0f0e; }
        .deck-span-seg button:disabled { opacity: 0.35; cursor: not-allowed; }
        body.deck-editing .deck-tile {
          outline: 1.5px dashed rgba(255,107,74,0.52); outline-offset: -2px;
        }
        body.deck-editing .deck-tile.is-selected {
          outline: 2px solid var(--coral); outline-offset: -1px;
          box-shadow: 0 0 0 2px rgba(255,107,74,0.32), 0 0 18px rgba(255,107,74,0.28);
        }
        body.deck-editing .deck-tile.is-swap-src {
          outline: 2px solid var(--amber); outline-offset: -1px;
          box-shadow: 0 0 0 2px rgba(251,191,36,0.35);
        }
        body.deck-editing .deck-tile.is-drop-target {
          outline: 2px dashed var(--mint); outline-offset: 0px;
          background: rgba(52,211,153,0.14);
        }
        .deck-drag-handle {
          position: absolute; top: 5px; right: 5px; width: 22px; height: 22px;
          border-radius: 6px; border: 1px solid rgba(247,245,239,0.22);
          background: rgba(15,15,14,0.82); color: var(--paper);
          font-size: 11px; line-height: 1; font-weight: 700;
          display: inline-flex; align-items: center; justify-content: center;
          cursor: grab; touch-action: none; z-index: 4; padding: 0;
        }
        .deck-drag-handle:active { cursor: grabbing; background: var(--coral); color: #0f0f0e; }
        .deck-bar-btn {
          width: 32px; height: 32px; border-radius: 9px;
          border: 1px solid var(--border); background: var(--surface2); color: var(--paper);
          font-size: 13px; font-weight: 700; cursor: pointer; flex: 0 0 auto;
          display: inline-flex; align-items: center; justify-content: center;
          transition: transform 120ms var(--ease-out), border-color 140ms ease, color 140ms ease;
        }
        .deck-bar-btn:active { transform: scale(0.92); }
        .deck-bar-btn.on { border-color: var(--amber); color: var(--amber); }
        #deck-chrome-btn { display: none; width: auto; padding: 0 8px; font-size: 12px; gap: 3px; }
        #deck-dim-btn { width: auto; padding: 0 7px; font-size: 10px; font-family: ui-monospace, monospace; }

        #deck-exit-pill {
          position: fixed; top: calc(var(--safe-top) + 4px); right: calc(var(--safe-right) + 4px);
          width: 44px; height: 44px; padding: 0; border: 0; background: transparent;
          display: none; align-items: center; justify-content: center;
          z-index: 60; cursor: pointer;
        }
        body.deck-docked #deck-exit-pill { display: inline-flex; }
        #deck-exit-pill .deck-exit-badge {
          width: 32px; height: 32px; border-radius: 999px;
          background: rgba(25,24,22,0.78); border: 1px solid rgba(247,245,239,0.20);
          color: var(--paper); font-size: 14px; font-weight: 700;
          display: flex; align-items: center; justify-content: center;
          backdrop-filter: blur(12px); -webkit-backdrop-filter: blur(12px);
          opacity: 0.72; transition: opacity 150ms ease, transform 120ms var(--ease-out);
        }
        #deck-exit-pill:active .deck-exit-badge { opacity: 1; transform: scale(0.9); }

        #deck-grid-scroll {
          flex: 1; overflow-y: auto; -webkit-overflow-scrolling: touch; touch-action: pan-y;
          padding: 10px 10px calc(var(--safe-bot) + 12px);
          overscroll-behavior-y: contain;
        }
        #deck-grid {
          display: grid;
          grid-template-columns: repeat(4, minmax(0, 1fr));
          grid-auto-rows: minmax(68px, auto);
          grid-auto-flow: row dense;
          gap: 10px;
          transform: translate(var(--deck-shift-x, 0px), var(--deck-shift-y, 0px));
          transition: transform 800ms ease;
        }
        @media (orientation: landscape) and (max-width: 599px) {
          #deck-grid { grid-template-columns: repeat(6, minmax(0, 1fr)); }
        }
        @media (orientation: landscape) and (min-width: 600px) {
          #deck-grid { grid-template-columns: repeat(8, minmax(0, 1fr)); }
        }

        /* Sunken key well + raised beveled cap */
        .deck-tile {
          --d-accent: var(--coral);
          position: relative; min-width: 0; min-height: 68px;
          border-radius: 14px; padding: 3px;
          background: #0d0c0b;
          border: 1px solid rgba(247,245,239,0.07);
          box-shadow: inset 0 2px 6px rgba(0,0,0,0.68);
          display: flex; user-select: none; -webkit-user-select: none;
          touch-action: manipulation;
        }
        .deck-tile[data-sw="1"] { grid-column: span 1; }
        .deck-tile[data-sw="2"] { grid-column: span 2; }
        .deck-tile[data-sw="3"] { grid-column: span 3; }
        .deck-tile[data-sw="4"] { grid-column: span 4; }
        .deck-tile[data-sh="1"] { grid-row: span 1; }
        .deck-tile[data-sh="2"] { grid-row: span 2; min-height: 146px; }
        .deck-tile.kind-slider,
        .deck-tile.kind-dial { touch-action: none; }

        .deck-cap {
          position: relative; flex: 1; min-width: 0;
          border-radius: 11px; border: 1px solid rgba(247,245,239,0.09);
          background: linear-gradient(180deg, #272521 0%, #1a1917 100%);
          box-shadow: inset 0 1px 0 rgba(247,245,239,0.10), 0 3px 6px rgba(0,0,0,0.42);
          color: var(--paper); padding: 7px 8px 6px 10px;
          display: flex; flex-direction: column; justify-content: space-between;
          overflow: hidden; cursor: pointer; text-align: left;
          transition: transform 80ms var(--ease-out), border-color 140ms ease, background 140ms ease, box-shadow 120ms ease;
        }
        .deck-cap::before {
          content: ""; position: absolute; left: 0; top: 8px; bottom: 8px; width: 3px;
          border-radius: 0 3px 3px 0; background: var(--d-accent); opacity: 0.88;
        }
        .deck-tile.is-pressed .deck-cap {
          transform: translateY(2px) scale(0.985);
          box-shadow: inset 0 1px 2px rgba(0,0,0,0.55), 0 1px 2px rgba(0,0,0,0.4);
          transition: transform 12ms linear, box-shadow 12ms linear;
        }
        .deck-tile.is-on .deck-cap {
          border-color: var(--d-accent);
          background: linear-gradient(180deg, rgba(52,211,153,0.18) 0%, rgba(25,24,22,0.96) 100%);
        }
        .deck-tile.is-on .deck-cap::before { opacity: 1; box-shadow: 0 0 8px var(--d-accent); }
        .deck-tile.is-pending .deck-cap { opacity: 0.78; }
        .deck-tile.is-ok .deck-cap {
          border-color: var(--mint) !important;
          box-shadow: inset 0 0 0 1px rgba(52,211,153,0.45), 0 0 12px rgba(52,211,153,0.28);
        }
        .deck-tile.is-armed .deck-cap {
          border-color: var(--amber) !important;
          box-shadow: inset 0 0 0 1px rgba(251,191,36,0.50), 0 0 12px rgba(251,191,36,0.24);
        }
        .deck-tile.is-error .deck-cap {
          border-color: var(--danger) !important;
          animation: deck-shake 260ms ease;
        }
        @keyframes deck-shake {
          0%, 100% { transform: translateX(0); }
          20% { transform: translateX(-5px); }
          40% { transform: translateX(5px); }
          60% { transform: translateX(-3px); }
          80% { transform: translateX(3px); }
        }
        .deck-key-top {
          display: flex; align-items: center; justify-content: space-between; gap: 4px; width: 100%;
        }
        .deck-icon-box {
          width: 20px; height: 20px; color: var(--d-accent); flex: 0 0 auto;
          display: inline-flex; align-items: center; justify-content: center;
          font-size: 14px; line-height: 1;
        }
        .deck-icon-box svg { width: 18px; height: 18px; display: block; }
        .deck-status-slot {
          display: inline-flex; align-items: center; gap: 3px; flex: 0 0 auto;
        }
        .deck-latch-dot {
          width: 6px; height: 6px; border-radius: 50%; background: rgba(247,245,239,0.20);
        }
        .deck-tile.is-on .deck-latch-dot { background: var(--mint); box-shadow: 0 0 6px var(--mint); }
        .deck-spinner {
          width: 11px; height: 11px; border-radius: 50%;
          border: 1.8px solid rgba(247,245,239,0.22); border-top-color: var(--paper);
          display: none; animation: deck-spin 0.65s linear infinite;
        }
        .deck-tile.is-running .deck-spinner { display: inline-block; }
        @keyframes deck-spin { to { transform: rotate(360deg); } }
        .deck-step-badge {
          font-size: 9px; font-weight: 700; font-family: ui-monospace, monospace;
          color: var(--danger); background: rgba(239,68,68,0.16);
          border: 1px solid rgba(239,68,68,0.40); border-radius: 5px; padding: 0 4px;
        }
        .deck-hold-ring {
          position: absolute; right: 5px; top: 5px; width: 18px; height: 18px;
          pointer-events: none; opacity: 0; transition: opacity 100ms ease;
        }
        .deck-tile.is-holding .deck-hold-ring { opacity: 1; }
        .deck-key-bottom { min-width: 0; width: 100%; }
        .deck-title {
          font-size: 11.5px; font-weight: 700; line-height: 1.15; color: var(--paper);
          white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
        }
        .deck-legend {
          font-size: 9.5px; font-weight: 600; line-height: 1.2; color: var(--muted);
          font-family: ui-monospace, "SF Mono", Menlo, monospace;
          white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
          margin-top: 1px;
        }
        .deck-tile.is-armed .deck-legend { color: var(--amber); }

        /* Linear Slider Keycap */
        .deck-slider-cap {
          justify-content: space-between; gap: 5px; cursor: ns-resize;
        }
        .deck-slider-cap.horiz { cursor: ew-resize; }
        .deck-slider-hdr {
          display: flex; align-items: center; justify-content: space-between; gap: 6px; width: 100%;
        }
        .deck-slider-val {
          font-size: 11.5px; font-weight: 700; font-family: ui-monospace, "SF Mono", Menlo, monospace;
          font-variant-numeric: tabular-nums; color: var(--paper); flex-shrink: 0;
        }
        .deck-slider-track {
          position: relative; width: 100%; height: 14px; border-radius: 7px;
          background: #0d0c0b; border: 1px solid rgba(247,245,239,0.12);
          overflow: hidden; flex-shrink: 0;
        }
        .deck-slider-fill {
          position: absolute; left: 0; top: 0; bottom: 0; width: 50%;
          background: var(--d-accent); opacity: 0.88; border-radius: 6px;
        }
        .deck-slider-ticks {
          position: absolute; inset: 0; pointer-events: none;
          background-image: repeating-linear-gradient(to right, transparent 0, transparent calc(10% - 1px), rgba(15,15,14,0.45) calc(10% - 1px), rgba(15,15,14,0.45) 10%);
        }
        .deck-slider-cap.vert {
          align-items: center; text-align: center; padding: 7px 6px 7px 9px;
        }
        .deck-slider-cap.vert .deck-slider-hdr { flex-direction: column; gap: 2px; }
        .deck-slider-cap.vert .deck-slider-track {
          flex: 1; width: 18px; height: auto; min-height: 54px;
        }
        .deck-slider-cap.vert .deck-slider-fill {
          left: 0; right: 0; top: auto; bottom: 0; width: 100%; height: 50%;
        }
        .deck-slider-cap.vert .deck-slider-ticks {
          background-image: repeating-linear-gradient(to top, transparent 0, transparent calc(10% - 1px), rgba(15,15,14,0.45) calc(10% - 1px), rgba(15,15,14,0.45) 10%);
        }

        /* Rotary Dial Keycap */
        .deck-dial-cap {
          flex-direction: row; align-items: center; justify-content: space-between; gap: 8px;
          cursor: ns-resize; padding: 6px 10px 6px 11px;
        }
        .deck-tile[data-sw="1"][data-sh="1"] .deck-dial-cap {
          flex-direction: column; justify-content: center; gap: 2px; padding: 4px 6px 4px 9px;
        }
        .deck-dial-meta { min-width: 0; flex: 1; display: flex; flex-direction: column; gap: 1px; }
        .deck-dial-svg {
          width: 46px; height: 46px; flex: 0 0 46px; overflow: visible;
        }
        .deck-tile[data-sw="1"][data-sh="1"] .deck-dial-svg { width: 38px; height: 38px; flex: 0 0 38px; }
        .deck-tile[data-sw="2"][data-sh="2"] .deck-dial-svg { width: 82px; height: 82px; flex: 0 0 82px; }
        .deck-dial-fine {
          display: none; font-size: 9px; font-weight: 700; font-family: ui-monospace, monospace;
          color: var(--amber); background: rgba(251,191,36,0.16);
          border: 1px solid rgba(251,191,36,0.40); border-radius: 5px; padding: 0 4px; width: fit-content;
        }
        .deck-tile.is-fine .deck-dial-fine { display: inline-block; }

        .deck-empty {
          grid-column: 1 / -1; text-align: center; color: var(--muted); font-size: 13px;
          padding: 36px 16px; border: 1px dashed var(--border); border-radius: 14px;
        }

        /* Deck Phase 4 Editor Sheet */
        #deck-sheet-backdrop {
          position: fixed; inset: 0; background: rgba(0,0,0,0.62); z-index: 48;
          display: flex; align-items: flex-end; justify-content: center; padding: 10px;
          opacity: 1; pointer-events: auto;
          transition: opacity 200ms ease, visibility 200ms ease;
        }
        #deck-sheet-backdrop.is-hidden { opacity: 0; visibility: hidden; pointer-events: none; }
        #deck-sheet {
          max-height: 76dvh; overflow-y: auto; -webkit-overflow-scrolling: touch; touch-action: pan-y;
          display: flex; flex-direction: column; gap: 10px;
        }
        #deck-sheet-backdrop.is-hidden #deck-sheet {
          transform: translateY(calc(100% + 24px));
          transition-duration: 180ms;
        }
        .ds-tabs {
          display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 4px;
          background: var(--bg); border: 1px solid var(--border); border-radius: 10px; padding: 2px;
        }
        .ds-tabs button {
          min-height: 34px; border: 0; border-radius: 8px; background: transparent;
          color: var(--muted); font-size: 11px; font-weight: 700; cursor: pointer;
        }
        .ds-tabs button.active { background: var(--surface2); color: var(--paper); }
        .ds-field { display: flex; flex-direction: column; gap: 4px; }
        .ds-label {
          font-size: 10px; font-weight: 700; letter-spacing: 0.05em; text-transform: uppercase; color: var(--muted);
        }
        .ds-row { display: flex; gap: 6px; align-items: center; flex-wrap: wrap; }
        .ds-grid-2 { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 8px; }
        .ds-input, .ds-select, .ds-textarea {
          width: 100%; background: var(--bg); color: var(--paper);
          border: 1px solid var(--border); border-radius: 10px;
          padding: 9px 10px; font-size: 13px; outline: none; font-family: inherit;
        }
        .ds-textarea { min-height: 62px; resize: vertical; }
        .ds-input:focus, .ds-select:focus, .ds-textarea:focus { border-color: var(--coral); }
        .ds-swatch-row { display: flex; gap: 8px; align-items: center; flex-wrap: wrap; }
        .ds-swatch {
          width: 28px; height: 28px; border-radius: 999px; border: 2px solid transparent;
          cursor: pointer; padding: 0;
        }
        .ds-swatch.active { border-color: var(--paper); box-shadow: 0 0 0 2px var(--bg) inset; }
        .ds-icon-grid {
          display: grid; grid-template-columns: repeat(7, minmax(0, 1fr)); gap: 5px;
          max-height: 118px; overflow-y: auto; padding: 2px;
        }
        .ds-icon-btn {
          height: 36px; border-radius: 8px; border: 1px solid var(--border);
          background: var(--bg); color: var(--paper); cursor: pointer;
          display: inline-flex; align-items: center; justify-content: center;
        }
        .ds-icon-btn svg { width: 16px; height: 16px; }
        .ds-icon-btn.active { border-color: var(--coral); background: rgba(255,107,74,0.16); color: var(--coral); }
        .ds-preset-list { display: flex; flex-direction: column; gap: 6px; }
        .ds-preset-btn {
          min-height: 44px; padding: 8px 12px; border-radius: 11px;
          border: 1px solid var(--border); background: var(--bg); color: var(--paper);
          display: flex; align-items: center; justify-content: space-between; gap: 8px;
          font-size: 13px; font-weight: 600; cursor: pointer; text-align: left;
        }
        .ds-preset-btn:active { transform: scale(0.98); }
        .ds-macro-step {
          background: var(--bg); border: 1px solid var(--border); border-radius: 10px;
          padding: 8px; display: flex; flex-direction: column; gap: 6px;
        }
        .ds-macro-hdr { display: flex; align-items: center; gap: 5px; }
        .ds-macro-hdr .ds-select { flex: 1; padding: 6px 8px; font-size: 12px; }
        .ds-mini-btn {
          height: 28px; min-width: 28px; padding: 0 7px; border-radius: 7px;
          border: 1px solid var(--border); background: var(--surface2); color: var(--paper);
          font-size: 11px; font-weight: 700; cursor: pointer;
        }
        .ds-mini-btn.danger { color: var(--danger); border-color: rgba(239,68,68,0.45); }
        .ds-err { font-size: 11.5px; color: var(--danger); min-height: 14px; }
        .ds-note {
          font-size: 11.5px; color: var(--muted); background: var(--bg);
          border: 1px solid var(--border); border-radius: 10px; padding: 8px 10px; line-height: 1.4;
        }
        .ds-actions { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 7px; margin-top: 2px; }
        .ds-actions button {
          min-height: 40px; padding: 0 10px; border-radius: 11px; border: 1px solid var(--border);
          background: var(--surface2); color: var(--paper); font-size: 12.5px; font-weight: 700; cursor: pointer;
        }
        .ds-actions button.primary { background: var(--coral); color: #0f0f0e; border-color: transparent; }
        .ds-actions button.danger { color: var(--danger); border-color: rgba(239,68,68,0.45); background: rgba(239,68,68,0.12); }
        .ds-mod-row { display: flex; gap: 5px; align-items: center; flex-wrap: wrap; }
        .ds-mod-row .kbtn { min-height: 36px; padding: 0 12px; }
        .ds-capture-btn.on { background: var(--coral); color: #0f0f0e; border-color: transparent; }

        /* Approval Sheet (Vaul-style drawer curve, faster exit than enter) */
        #sheet-backdrop {
          position: fixed; inset: 0; background: rgba(0,0,0,0.58); z-index: 50;
          display: flex; align-items: flex-end; justify-content: center; padding: 12px;
          opacity: 1; pointer-events: auto;
          transition: opacity 220ms ease, visibility 220ms ease;
        }
        #sheet-backdrop.is-hidden { opacity: 0; visibility: hidden; pointer-events: none; }
        .sheet {
          width: 100%; max-width: 460px; background: var(--surface);
          border: 1px solid var(--border); border-radius: 22px;
          padding: 12px 18px calc(var(--safe-bot) + 18px);
          box-shadow: 0 -16px 48px rgba(0,0,0,0.65);
          transform: translateY(0);
          transition: transform 320ms var(--ease-drawer);
          will-change: transform;
        }
        .sheet-handle { width: 38px; height: 4px; border-radius: 999px; background: rgba(247,245,239,0.22); margin: 0 auto 12px; }
        #sheet-backdrop.is-hidden .sheet {
          transform: translateY(calc(100% + 24px));
          transition-duration: 200ms;
        }
        .sheet.dragging { transition: none; }
        .sheet h3 { margin: 0 0 6px; font-size: 16px; }
        .sheet p { margin: 0 0 12px; font-size: 13px; color: var(--muted); }
        .sheet code {
          display: block; background: var(--bg); border: 1px solid var(--border);
          border-radius: 10px; padding: 10px 12px; font-size: 13px; color: var(--amber);
          word-break: break-word; margin-bottom: 14px;
        }
        .sheet-actions { display: flex; gap: 10px; }
        .sheet-actions button {
          flex: 1; padding: 13px; border-radius: 13px; border: 0; font-size: 15px; font-weight: 700; cursor: pointer;
          transition: transform 140ms var(--ease-out);
        }
        .sheet-actions button:active { transform: scale(0.97); }
        .btn-deny { background: var(--surface2); color: var(--paper); }
        .btn-allow { background: var(--coral); color: #0f0f0e; }

        /* Stage 2 Android / Cross-Platform controls */
        #secure-warn {
          display: flex; align-items: center; gap: 6px; padding: 6px 12px;
          background: rgba(251,191,36,0.14); border-bottom: 1px solid rgba(251,191,36,0.32);
          color: var(--amber); font-size: 12px; font-weight: 600; flex-shrink: 0;
        }
        #android-bar {
          display: flex; align-items: center; gap: 5px; padding: 6px 24px 6px 8px;
          background: var(--surface); border-top: 1px solid var(--border);
          overflow-x: auto; -webkit-overflow-scrolling: touch; flex-shrink: 0;
          scrollbar-width: none;
          -webkit-mask-image: linear-gradient(to right, #000 0%, #000 calc(100% - 26px), transparent 100%);
          mask-image: linear-gradient(to right, #000 0%, #000 calc(100% - 26px), transparent 100%);
        }
        #android-bar.at-end {
          -webkit-mask-image: none; mask-image: none; padding-right: 8px;
        }
        #android-bar::-webkit-scrollbar { display: none; }
        .abtn {
          background: var(--surface2); color: var(--paper); border: 1px solid var(--border);
          border-radius: 9px; min-height: 36px; padding: 0 10px; font-size: 11px; font-weight: 600;
          display: inline-flex; align-items: center; justify-content: center;
          white-space: nowrap; flex-shrink: 0; cursor: pointer; text-decoration: none;
        }
        .abtn.on { background: var(--coral); color: #0f0f0e; border-color: var(--coral); }
        #feed-toggle-btn.on { background: rgba(52,211,153,0.12); color: var(--mint); border-color: rgba(52,211,153,0.45); }
        #feed-toggle-btn.paused { color: var(--muted); border-color: var(--border); background: var(--surface2); }

        /* Mobile-first btop Stats Tab */
        #stats-wrap {
          position: absolute; inset: 0; overflow-y: auto; -webkit-overflow-scrolling: touch;
          touch-action: pan-y; background: var(--bg); padding: 10px 12px 18px;
          display: flex; flex-direction: column; gap: 10px;
        }
        .st-card {
          background: var(--surface); border: 1px solid var(--border); border-radius: 14px;
          padding: 11px 12px; display: flex; flex-direction: column; gap: 8px;
        }
        .st-head {
          display: flex; align-items: baseline; justify-content: space-between; gap: 8px;
        }
        .st-title {
          font-size: 11px; font-weight: 700; letter-spacing: 0.06em; text-transform: uppercase;
          color: var(--muted);
        }
        .st-big {
          font-size: 18px; font-weight: 700; font-family: ui-monospace, "SF Mono", Menlo, monospace;
          font-variant-numeric: tabular-nums; color: var(--paper); line-height: 1.1;
        }
        .st-mono {
          font-size: 11px; font-family: ui-monospace, "SF Mono", Menlo, monospace;
          font-variant-numeric: tabular-nums; color: var(--muted);
        }
        .st-pills { display: flex; flex-wrap: wrap; gap: 6px; align-items: center; }
        .st-pill {
          display: inline-flex; align-items: center; gap: 4px;
          font-size: 10px; font-weight: 600; font-family: ui-monospace, monospace;
          font-variant-numeric: tabular-nums; color: var(--paper);
          background: var(--bg); border: 1px solid var(--border); border-radius: 7px; padding: 3px 7px;
        }
        .st-pill.mint { color: var(--mint); border-color: rgba(52,211,153,0.35); background: rgba(52,211,153,0.08); }
        .st-pill.amber { color: var(--amber); border-color: rgba(251,191,36,0.35); background: rgba(251,191,36,0.08); }
        .st-pill.danger { color: var(--danger); border-color: rgba(239,68,68,0.40); background: rgba(239,68,68,0.10); }
        .st-spark {
          width: 100%; height: 58px; display: block; border-radius: 8px;
          background: var(--bg); border: 1px solid rgba(247,245,239,0.06);
        }
        .st-cores {
          display: flex; align-items: flex-end; gap: 3px; height: 28px; padding: 3px 4px;
          background: var(--bg); border-radius: 8px; border: 1px solid rgba(247,245,239,0.06);
        }
        .st-core-bar {
          flex: 1; min-width: 4px; border-radius: 2px 2px 1px 1px; background: var(--mint);
          height: 2px; transition: height 180ms ease, background-color 180ms ease;
        }
        .st-mem-bar {
          display: flex; width: 100%; height: 12px; border-radius: 6px; overflow: hidden;
          background: var(--bg); border: 1px solid rgba(247,245,239,0.06);
        }
        .st-mem-seg { height: 100%; width: 0%; transition: width 220ms ease; }
        .st-mem-wired { background: var(--coral); }
        .st-mem-active { background: var(--amber); }
        .st-mem-comp { background: #818cf8; }
        .st-legend {
          display: flex; flex-wrap: wrap; gap: 8px; align-items: center; justify-content: space-between;
          font-size: 10px; font-family: ui-monospace, monospace; font-variant-numeric: tabular-nums; color: var(--muted);
        }
        .st-dot { display: inline-block; width: 7px; height: 7px; border-radius: 2px; margin-right: 4px; vertical-align: middle; }
        .st-bar-track {
          width: 100%; height: 9px; border-radius: 5px; overflow: hidden;
          background: var(--bg); border: 1px solid rgba(247,245,239,0.06);
        }
        .st-bar-fill { height: 100%; width: 0%; background: var(--mint); transition: width 220ms ease, background-color 180ms ease; }
        .st-health-grid {
          display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 6px;
        }
        .st-kv {
          background: var(--bg); border: 1px solid rgba(247,245,239,0.06); border-radius: 8px;
          padding: 6px 7px; min-width: 0;
        }
        .st-kv-k { font-size: 9px; color: var(--muted); text-transform: uppercase; letter-spacing: 0.05em; }
        .st-kv-v {
          font-size: 11px; font-weight: 700; color: var(--paper); font-family: ui-monospace, monospace;
          font-variant-numeric: tabular-nums; white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
          margin-top: 2px;
        }
        .st-kv-v.ok { color: var(--mint); }
        .st-kv-v.warn { color: var(--amber); }
        .st-kv-v.err { color: var(--danger); }
        .st-proc-hdr, .st-proc-row {
          display: grid; grid-template-columns: 46px minmax(0, 1fr) 52px 58px; gap: 6px; align-items: center;
          font-family: ui-monospace, "SF Mono", Menlo, monospace; font-variant-numeric: tabular-nums;
        }
        .st-proc-hdr {
          font-size: 10px; color: var(--muted); padding: 0 4px 4px; border-bottom: 1px solid var(--border);
        }
        .st-proc-row {
          font-size: 11px; color: var(--paper); padding: 5px 4px;
          border-bottom: 1px solid rgba(247,245,239,0.04);
        }
        .st-proc-row:last-child { border-bottom: 0; }
        .st-proc-name { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; font-family: -apple-system, BlinkMacSystemFont, system-ui, sans-serif; }
        .st-num { text-align: right; }
        .seg-sm { display: inline-flex; background: var(--bg); border: 1px solid var(--border); border-radius: 9px; padding: 2px; flex-shrink: 0; }
        .seg-sm button {
          background: transparent; color: var(--muted); border: 0; border-radius: 7px;
          padding: 4px 7px; font-size: 11px; font-weight: 600; cursor: pointer; white-space: nowrap;
        }
        .seg-sm button.active { background: var(--surface2); color: var(--paper); }

        /* macOS Control Center Tab (Next-Phase B) */
        #control-wrap {
          position: absolute; inset: 0; overflow-y: auto; -webkit-overflow-scrolling: touch;
          touch-action: pan-y; background: var(--bg); padding: 10px 12px 20px;
          display: flex; flex-direction: column; gap: 10px;
        }
        .cc-grid {
          display: flex; flex-direction: column; gap: 10px;
        }
        .cc-power-strip {
          display: flex; gap: 6px; overflow-x: auto; scrollbar-width: none; padding-bottom: 2px;
        }
        .cc-power-strip::-webkit-scrollbar { display: none; }
        .cc-pill-btn {
          min-height: 44px; padding: 0 12px; border-radius: 12px;
          border: 1px solid var(--border); background: var(--surface); color: var(--paper);
          font-size: 12px; font-weight: 600; white-space: nowrap; flex-shrink: 0;
          display: inline-flex; align-items: center; gap: 6px; cursor: pointer;
          transition: transform 140ms var(--ease-out), border-color 160ms ease, background-color 160ms ease;
        }
        .cc-pill-btn:active { transform: scale(0.96); }
        .cc-pill-btn.on { border-color: rgba(52,211,153,0.45); background: rgba(52,211,153,0.12); color: var(--mint); }
        .cc-pill-btn.warn { border-color: rgba(251,191,36,0.45); background: rgba(251,191,36,0.12); color: var(--amber); }
        .cc-pill-btn.coral { border-color: rgba(255,107,74,0.45); background: rgba(255,107,74,0.14); color: var(--coral); }
        .cc-bento-top {
          display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 10px;
        }
        .cc-card {
          background: var(--surface); border: 1px solid var(--border); border-radius: 14px;
          padding: 10px; display: flex; flex-direction: column; gap: 8px; min-width: 0;
        }
        .cc-card-hdr {
          display: flex; align-items: center; justify-content: space-between; gap: 6px; min-width: 0;
        }
        .cc-card-title {
          font-size: 10px; font-weight: 700; letter-spacing: 0.06em; text-transform: uppercase; color: var(--muted);
          white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
        }
        .cc-src-badge {
          font-size: 9px; font-weight: 600; font-family: ui-monospace, monospace;
          color: var(--muted); background: var(--bg); border: 1px solid var(--border);
          border-radius: 6px; padding: 2px 5px; white-space: nowrap; flex-shrink: 0;
        }
        .cc-tile {
          display: flex; align-items: center; gap: 6px; min-height: 44px; min-width: 0;
        }
        .cc-tile.pending .cc-toggle-icon {
          animation: cc-pulse 0.9s ease-in-out infinite alternate;
        }
        @keyframes cc-pulse { from { opacity: 0.55; } to { opacity: 1; } }
        .cc-toggle-icon {
          width: 44px; height: 44px; border-radius: 50%; flex: 0 0 44px;
          border: 1px solid var(--border); background: var(--surface2); color: var(--muted);
          font-size: 16px; display: inline-flex; align-items: center; justify-content: center;
          cursor: pointer; transition: transform 140ms var(--ease-out), background-color 160ms ease, color 160ms ease;
        }
        .cc-toggle-icon:active { transform: scale(0.94); }
        .cc-toggle-icon.on { background: var(--mint); color: #0f0f0e; border-color: transparent; }
        .cc-toggle-icon.amber { background: var(--amber); color: #0f0f0e; border-color: transparent; }
        .cc-toggle-icon.coral { background: var(--coral); color: #0f0f0e; border-color: transparent; }
        .cc-tile-body {
          flex: 1; min-width: 0; min-height: 44px; border: 0; background: transparent;
          color: var(--paper); text-align: left; padding: 0 2px; cursor: pointer;
          display: flex; flex-direction: column; justify-content: center; gap: 1px;
        }
        .cc-tile-name {
          font-size: 12px; font-weight: 700; display: flex; align-items: center; justify-content: space-between; gap: 2px;
          white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
        }
        .cc-tile-sub {
          font-size: 10px; color: var(--muted); white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
        }
        .cc-chev { color: var(--muted); font-size: 12px; flex-shrink: 0; }
        .cc-mini-grid {
          display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 6px;
        }
        .cc-mini-btn {
          min-height: 44px; border-radius: 11px; border: 1px solid var(--border);
          background: var(--bg); color: var(--paper); font-size: 11px; font-weight: 600;
          padding: 4px 6px; cursor: pointer; display: flex; flex-direction: column;
          align-items: center; justify-content: center; gap: 2px;
        }
        .cc-mini-btn.on { background: rgba(255,107,74,0.16); border-color: rgba(255,107,74,0.5); color: var(--coral); }
        .cc-slider-card { gap: 4px; }
        .cc-slider-row {
          display: flex; align-items: center; gap: 8px; min-height: 44px;
        }
        .cc-slider-val {
          font-size: 12px; font-weight: 700; font-family: ui-monospace, monospace;
          font-variant-numeric: tabular-nums; color: var(--paper); min-width: 38px; text-align: right;
        }
        .cc-range {
          --slider-track-size: 8px;
          --slider-thumb-size: 22px;
          --slider-track-radius: 999px;
          --slider-track-color: var(--bg);
          --slider-fill-color: var(--coral);
          --slider-progress: 50%;
          appearance: none; -webkit-appearance: none;
          flex: 1; min-width: 0; height: 44px; margin: 0; padding: 0; border: 0;
          background: transparent; cursor: pointer; touch-action: none;
        }
        .cc-range:disabled { opacity: 0.4; cursor: not-allowed; }
        .cc-range:focus-visible { outline: 2px solid var(--coral); outline-offset: 2px; border-radius: 8px; }
        .cc-range::-webkit-slider-runnable-track {
          height: var(--slider-track-size); border-radius: var(--slider-track-radius);
          border: 1px solid rgba(247,245,239,0.16);
          background: linear-gradient(to right, var(--slider-fill-color) var(--slider-progress), var(--slider-track-color) var(--slider-progress));
        }
        .cc-range::-webkit-slider-thumb {
          -webkit-appearance: none; appearance: none;
          width: var(--slider-thumb-size); height: var(--slider-thumb-size);
          margin-top: calc((var(--slider-track-size) - var(--slider-thumb-size)) / 2 - 1px);
          border-radius: 50%; border: 0; background: var(--paper);
          box-shadow: 0 2px 8px rgba(0,0,0,0.45);
        }
        .cc-range::-moz-range-track {
          height: var(--slider-track-size); border-radius: var(--slider-track-radius);
          border: 1px solid rgba(247,245,239,0.16); background: var(--slider-track-color);
        }
        .cc-range::-moz-range-progress {
          height: var(--slider-track-size); border-radius: var(--slider-track-radius); background: var(--slider-fill-color);
        }
        .cc-range::-moz-range-thumb {
          width: var(--slider-thumb-size); height: var(--slider-thumb-size);
          border-radius: 50%; border: 0; background: var(--paper);
        }
        .cc-media-row { display: flex; align-items: center; gap: 10px; min-width: 0; }
        .cc-media-art {
          width: 44px; height: 44px; border-radius: 10px; background: var(--surface2);
          border: 1px solid var(--border); flex: 0 0 44px;
          display: flex; align-items: center; justify-content: center; font-size: 18px; color: var(--coral);
        }
        .cc-media-meta { flex: 1; min-width: 0; }
        .cc-media-title { font-size: 13px; font-weight: 700; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
        .cc-media-sub { font-size: 11px; color: var(--muted); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
        .cc-media-ctrls { display: flex; gap: 4px; flex-shrink: 0; }
        .cc-media-btn {
          width: 44px; height: 44px; border-radius: 11px; border: 1px solid var(--border);
          background: var(--bg); color: var(--paper); font-size: 14px; cursor: pointer;
        }
        .cc-media-btn.play { background: var(--coral); color: #0f0f0e; border-color: transparent; font-weight: 700; }
        .cc-seg-row {
          display: flex; align-items: center; justify-content: space-between; gap: 8px; flex-wrap: wrap;
        }
        .cc-seg-label { font-size: 11px; font-weight: 600; color: var(--muted); }
        .cc-seg-btns {
          display: inline-flex; background: var(--bg); border: 1px solid var(--border); border-radius: 10px; padding: 2px;
        }
        .cc-seg-btns button {
          min-height: 36px; padding: 0 9px; border: 0; border-radius: 8px;
          background: transparent; color: var(--muted); font-size: 11px; font-weight: 600; cursor: pointer;
        }
        .cc-seg-btns button.active { background: var(--surface2); color: var(--paper); }
        .cc-extras-row { display: flex; flex-wrap: wrap; gap: 6px; }
        #cc-sheet-backdrop {
          position: fixed; inset: 0; background: rgba(0,0,0,0.58); z-index: 48;
          display: flex; align-items: flex-end; justify-content: center;
          transition: opacity 180ms ease, visibility 180ms ease;
        }
        #cc-sheet-backdrop.is-hidden { opacity: 0; visibility: hidden; pointer-events: none; }
        #cc-sheet-list {
          display: flex; flex-direction: column; gap: 6px; max-height: 46vh; overflow-y: auto; margin: 10px 0 12px;
        }
        .cc-sheet-item {
          min-height: 44px; padding: 8px 12px; border-radius: 11px; border: 1px solid var(--border);
          background: var(--bg); color: var(--paper); font-size: 13px; font-weight: 600;
          display: flex; align-items: center; justify-content: space-between; gap: 8px; cursor: pointer; text-align: left;
        }
        .cc-sheet-item.active { border-color: var(--mint); color: var(--mint); }
        .cc-sheet-empty { font-size: 12px; color: var(--muted); padding: 8px 2px; line-height: 1.4; }
        @media (min-width: 600px) {
          .cc-grid {
            display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 12px; align-items: start;
          }
          .cc-bento-top { display: contents; }
          .cc-power-strip { grid-column: 1 / -1; }
        }

        /* macOS-Style Collapsible Dock (Next-Phase C) — 60dp icon-only strip */
        #mac-dock {
          height: 60px; flex: 0 0 60px;
          display: flex; align-items: center; gap: 6px; padding: 6px 10px;
          background: rgba(25,24,22,0.92); backdrop-filter: blur(18px); -webkit-backdrop-filter: blur(18px);
          border-top: 1px solid var(--border);
          overflow-x: auto; -webkit-overflow-scrolling: touch; scrollbar-width: none;
          transition: height 200ms var(--ease-drawer), opacity 160ms ease;
        }
        #mac-dock::-webkit-scrollbar { display: none; }
        #mac-dock.hidden { display: none; }
        .dock-sep {
          width: 1px; height: 28px; background: var(--border); flex: 0 0 1px; margin: 0 2px;
        }
        .dock-item {
          position: relative; width: 44px; height: 48px; flex: 0 0 44px;
          border: 0; background: transparent; padding: 0 2px; cursor: pointer;
          display: flex; flex-direction: column; align-items: center; justify-content: flex-start; gap: 4px;
          transition: transform 140ms var(--ease-out);
        }
        .dock-item:active { transform: scale(0.92); }
        .dock-icon {
          width: 40px; height: 40px; border-radius: 10px; object-fit: cover;
          background: var(--surface2); border: 1px solid rgba(247,245,239,0.08);
          display: flex; align-items: center; justify-content: center;
          font-size: 16px; color: var(--paper); box-shadow: 0 4px 10px rgba(0,0,0,0.35);
          pointer-events: none;
        }
        .dock-item.active .dock-icon { box-shadow: 0 0 0 2px var(--coral), 0 4px 12px rgba(0,0,0,0.45); }
        .dock-dot {
          width: 4px; height: 4px; border-radius: 50%; background: transparent; flex: 0 0 4px;
        }
        .dock-item.running .dock-dot { background: var(--mint); }
        .dock-item.active .dock-dot { background: var(--coral); }
        .dock-item.recent .dock-dot { background: rgba(168,162,152,0.55); }
        .dock-empty { font-size: 11px; color: var(--muted); white-space: nowrap; padding: 0 6px; }

        /* macOS Application Selection Window (Frosted Overlay) */
        #app-launcher-backdrop {
          position: fixed; inset: 0; z-index: 45;
          background: rgba(15,15,14,0.86);
          backdrop-filter: blur(24px) saturate(1.4); -webkit-backdrop-filter: blur(24px) saturate(1.4);
          display: flex; flex-direction: column;
          padding: calc(var(--safe-top) + 12px) 12px calc(var(--safe-bot) + 10px);
          gap: 10px; transition: opacity 180ms ease, visibility 180ms ease;
        }
        #app-launcher-backdrop.is-hidden { opacity: 0; visibility: hidden; pointer-events: none; }
        .launcher-search-row { display: flex; align-items: center; gap: 8px; flex-shrink: 0; }
        #app-launcher-search {
          flex: 1; min-height: 44px; padding: 0 14px; border-radius: 14px;
          border: 1px solid var(--border); background: rgba(36,34,31,0.92); color: var(--paper);
          font-size: 15px; outline: none;
        }
        #app-launcher-search:focus { border-color: var(--coral); }
        #app-launcher-close {
          width: 44px; height: 44px; border-radius: 14px; border: 1px solid var(--border);
          background: var(--surface2); color: var(--paper); font-size: 16px; font-weight: 700; cursor: pointer;
        }
        .launcher-filters {
          display: flex; gap: 6px; overflow-x: auto; scrollbar-width: none; flex-shrink: 0;
        }
        .launcher-filters::-webkit-scrollbar { display: none; }
        .launcher-filter-btn {
          min-height: 36px; padding: 0 12px; border-radius: 10px; border: 1px solid var(--border);
          background: var(--surface); color: var(--muted); font-size: 12px; font-weight: 600;
          white-space: nowrap; flex-shrink: 0; cursor: pointer;
        }
        .launcher-filter-btn.active { background: var(--surface2); color: var(--paper); border-color: rgba(255,107,74,0.5); }
        #app-launcher-grid {
          flex: 1; overflow-y: auto; -webkit-overflow-scrolling: touch; touch-action: pan-y;
          display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 10px 6px;
          align-content: start; padding: 4px 2px 12px;
        }
        @media (min-width: 600px) {
          #app-launcher-grid { grid-template-columns: repeat(6, minmax(0, 1fr)); gap: 14px 10px; }
        }
        @media (min-width: 900px) {
          #app-launcher-grid { grid-template-columns: repeat(8, minmax(0, 1fr)); }
        }
        .app-tile {
          min-height: 88px; border: 0; background: transparent; color: var(--paper);
          display: flex; flex-direction: column; align-items: center; gap: 5px;
          padding: 4px 2px; border-radius: 12px; cursor: pointer;
          transition: transform 140ms var(--ease-out), background-color 140ms ease;
        }
        .app-tile:active { transform: scale(0.94); background: rgba(247,245,239,0.06); }
        .app-tile-icon-wrap {
          position: relative; width: 52px; height: 52px; border-radius: 13px;
          background: var(--surface2); box-shadow: 0 6px 16px rgba(0,0,0,0.45);
          display: flex; align-items: center; justify-content: center; overflow: hidden;
        }
        .app-tile-icon-wrap img { width: 52px; height: 52px; object-fit: cover; display: block; }
        .app-tile-fallback { font-size: 20px; font-weight: 700; color: var(--paper); }
        .app-tile-badge {
          position: absolute; right: 2px; bottom: 2px;
          font-size: 8px; font-weight: 700; padding: 1px 4px; border-radius: 5px;
          background: rgba(15,15,14,0.85); color: var(--amber); border: 1px solid rgba(251,191,36,0.35);
        }
        .app-tile-label {
          font-size: 11.5px; line-height: 1.2; text-align: center; max-width: 100%;
          display: -webkit-box; -webkit-line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden;
        }
        .app-tile-dot { width: 5px; height: 5px; border-radius: 50%; background: transparent; }
        .app-tile.running .app-tile-dot { background: var(--mint); }
        .app-tile.active .app-tile-dot { background: var(--coral); box-shadow: 0 0 0 2px rgba(255,107,74,0.35); }
        .launcher-footer {
          display: flex; align-items: center; justify-content: space-between; gap: 8px;
          padding-top: 8px; border-top: 1px solid var(--border); flex-shrink: 0;
        }
        .launcher-footer .chip-btn { min-height: 40px; padding: 0 12px; display: inline-flex; align-items: center; }
        #dock-sheet-backdrop {
          position: fixed; inset: 0; background: rgba(0,0,0,0.58); z-index: 47;
          display: flex; align-items: flex-end; justify-content: center;
          transition: opacity 180ms ease, visibility 180ms ease;
        }
        #dock-sheet-backdrop.is-hidden { opacity: 0; visibility: hidden; pointer-events: none; }
        #dock-sheet-body { display: flex; flex-direction: column; gap: 8px; max-height: 50vh; overflow-y: auto; margin: 10px 0 12px; }
        .dock-tile-grid { display: grid; grid-template-columns: repeat(5, minmax(0, 1fr)); gap: 6px; }
        .dock-action-row { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 6px; }
        #kbd-drawer {
          background: var(--surface); border-top: 1px solid var(--border);
          padding: 8px; display: flex; flex-direction: column; gap: 6px; flex-shrink: 0;
        }
        .kbd-type-row { display: flex; gap: 6px; }
        #type-input {
          flex: 1; background: var(--bg); color: var(--paper); border: 1px solid var(--border);
          border-radius: 10px; padding: 8px 10px; font-size: 14px; outline: none;
        }
        #type-input:focus { border-color: var(--coral); }
        .kbd-keys { display: flex; gap: 4px; overflow-x: auto; scrollbar-width: none; }
        .kbd-keys::-webkit-scrollbar { display: none; }
        .kbtn {
          background: var(--surface2); color: var(--paper); border: 1px solid var(--border);
          border-radius: 8px; padding: 7px 10px; font-size: 12px; font-weight: 600;
          min-width: 34px; text-align: center; flex-shrink: 0; cursor: pointer;
        }
        .kbtn.mod.on { background: var(--amber); color: #0f0f0e; border-color: var(--amber); }
        #ptt-btn.armed { border-color: var(--mint); box-shadow: 0 0 0 1px var(--mint); }

        @media (hover: hover) and (pointer: fine) {
          .el-row:hover { background: var(--surface2); }
          .btn-primary:hover, .btn-allow:hover { opacity: 0.92; }
        }
        @media (prefers-reduced-motion: reduce) {
          *, *::before, *::after {
            animation-duration: 0.01ms !important;
            transition-duration: 120ms !important;
          }
          #toast.is-hidden { transform: translateX(-50%) !important; }
        #sheet-backdrop.is-hidden .sheet { transform: none !important; }
        }
      </style>
    </head>
    <body>
      <div id="pair-view">
        <div class="pair-card">
          <img src="/icon.svg" alt="Glide">
          <h1>Glide Remote</h1>
          <p>Enter the pairing token shown by your Mac over Tailscale.</p>
          <input id="pair-token" class="pair-input" placeholder="XXXX-XXXX-XXXX" autocomplete="off" autocorrect="off" autocapitalize="characters" spellcheck="false">
          <button id="pair-submit" class="btn-primary">Connect</button>
          <div id="pair-err" class="pair-err"></div>
          <div class="pair-hint">glide remote token</div>
        </div>
      </div>

      <div id="app" class="hidden">
        <header>
          <span id="conn-dot" class="dot"></span>
          <div class="meta">
            <div id="meta-title" class="meta-title">Connecting…</div>
            <div id="meta-sub" class="meta-sub">0 B/s · Tailscale</div>
          </div>
          <div class="seg" role="tablist" aria-label="View mode">
            <button data-tier="video" role="tab" aria-selected="true" class="active">Feed</button>
            <button data-tier="deck" role="tab" aria-selected="false">Deck</button>
            <button data-tier="control" role="tab" aria-selected="false">Control</button>
            <button data-tier="stats" role="tab" aria-selected="false">Stats</button>
          </div>
          <button id="awake-btn" class="icon-btn" title="Keep Mac awake" aria-label="Keep Mac awake"><svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><circle cx="12" cy="12" r="4"/><path d="M12 2v3M12 19v3M4.93 4.93l2.12 2.12M16.95 16.95l2.12 2.12M2 12h3M19 12h3M4.93 19.07l2.12-2.12M16.95 7.05l2.12-2.12"/></svg></button>
        </header>

        <div id="banner" class="hidden">
          <div class="banner-row">
            <div id="banner-msg" class="banner-msg"></div>
            <div class="banner-actions">
              <button id="wake-btn" class="chip-btn accent hidden">Wake</button>
              <a id="vnc-btn" class="chip-btn hidden" href="#">Unlock (VNC)</a>
            </div>
          </div>
          <div id="banner-hints" class="banner-hints"></div>
        </div>

        <div id="secure-warn" class="hidden">Secure field focused — dictation blocked. Use your device directly or VNC unlock.</div>

        <main>
          <div id="canvas-wrap">
            <div id="stage-inner">
              <canvas id="mirror" width="1280" height="800"></canvas>
            </div>
            <div id="empty-canvas">
              <span id="empty-title">Waiting for display frame…</span>
              <span id="empty-sub" style="font-size:11px;opacity:.7">0 B/s when idle · password managers hidden</span>
              <button id="resume-feed-btn" class="chip-btn accent hidden" type="button">Resume Feed</button>
            </div>
            <button id="zoom-reset" class="hidden">1.0×</button>
          </div>

          <section id="deck-wrap" class="hidden" aria-label="Macro Deck">
            <div id="deck-bar">
              <div id="deck-pages" role="tablist" aria-label="Deck pages"></div>
              <div id="deck-bar-actions">
                <button id="deck-chrome-btn" class="deck-bar-btn" type="button" title="Toggle keyboard &amp; mic bar" aria-label="Toggle keyboard and mic bar">⌨ 🎤</button>
                <span id="deck-sync" class="cached" aria-live="polite">Cached</span>
                <button id="deck-edit-btn" class="deck-bar-btn" type="button" title="Edit Deck" aria-label="Edit Deck">✎</button>
                <button id="deck-dim-btn" class="deck-bar-btn" type="button" title="OLED Dim Mode" aria-label="Cycle OLED Dim Mode">Norm</button>
                <button id="deck-fullscreen-btn" class="deck-bar-btn" type="button" title="Full-screen Docked Mode" aria-label="Enter Docked Full-screen Mode">⤢</button>
              </div>
            </div>
            <div id="deck-edit-bar" class="hidden" role="toolbar" aria-label="Deck edit toolbar">
              <span id="deck-edit-label">Editing</span>
              <button id="deck-add-btn" class="deck-edit-pill primary" type="button">+ Add</button>
              <button id="deck-undo-btn" class="deck-edit-pill" type="button" disabled>Undo</button>
              <button id="deck-reset-btn" class="deck-edit-pill danger" type="button">Reset</button>
              <button id="deck-done-btn" class="deck-edit-pill" type="button">Done</button>
            </div>
            <div id="deck-sel-bar" class="hidden" role="toolbar" aria-label="Selected widget actions"></div>
            <div id="deck-grid-scroll">
              <div id="deck-grid" role="grid" aria-label="Deck controls"></div>
            </div>
            <button id="deck-exit-pill" type="button" aria-label="Exit docked full-screen mode"><span class="deck-exit-badge">✕</span></button>
          </section>

          <div id="control-wrap" class="hidden" aria-label="macOS Control Center">
            <div class="cc-grid">
              <div class="cc-power-strip">
                <button id="cc-lock-btn" class="cc-pill-btn">🔒 Lock</button>
                <button id="cc-sleep-btn" class="cc-pill-btn">🌙 Sleep</button>
                <button id="cc-awake-btn" class="cc-pill-btn"><svg width="14" height="14" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><circle cx="12" cy="12" r="4"/><path d="M12 2v3M12 19v3M4.93 4.93l2.12 2.12M16.95 16.95l2.12 2.12M2 12h3M19 12h3M4.93 19.07l2.12-2.12M16.95 7.05l2.12-2.12"/></svg><span id="cc-awake-lbl">Awake: Off</span></button>
                <button id="cc-vdisp-btn" class="cc-pill-btn">🖥 VDisp: Off</button>
                <button id="cc-refresh-btn" class="cc-pill-btn">⟳ Sync</button>
              </div>

              <div class="cc-bento-top">
                <div class="cc-card" id="cc-conn-card">
                  <div class="cc-card-hdr">
                    <span class="cc-card-title">Connectivity</span>
                    <span id="cc-mac-state" class="cc-src-badge">awake</span>
                  </div>
                  <div class="cc-tile" id="cc-wifi-tile">
                    <button id="cc-wifi-toggle" class="cc-toggle-icon" aria-label="Toggle Wi-Fi">◉</button>
                    <button id="cc-wifi-more" class="cc-tile-body" aria-label="Wi-Fi details">
                      <span class="cc-tile-name">Wi-Fi <span class="cc-chev">›</span></span>
                      <span id="cc-wifi-sub" class="cc-tile-sub">—</span>
                    </button>
                  </div>
                  <div class="cc-tile" id="cc-bt-tile">
                    <button id="cc-bt-toggle" class="cc-toggle-icon" aria-label="Toggle Bluetooth">ᛒ</button>
                    <button id="cc-bt-more" class="cc-tile-body" aria-label="Bluetooth devices">
                      <span class="cc-tile-name">Bluetooth <span class="cc-chev">›</span></span>
                      <span id="cc-bt-sub" class="cc-tile-sub">—</span>
                    </button>
                  </div>
                  <div class="cc-tile" id="cc-airdrop-tile">
                    <button id="cc-airdrop-toggle" class="cc-toggle-icon" aria-label="AirDrop">◎</button>
                    <button id="cc-airdrop-more" class="cc-tile-body" aria-label="AirDrop mode">
                      <span class="cc-tile-name">AirDrop <span class="cc-chev">›</span></span>
                      <span id="cc-airdrop-sub" class="cc-tile-sub">—</span>
                    </button>
                  </div>
                </div>

                <div class="cc-card" id="cc-focus-card">
                  <div class="cc-card-hdr">
                    <span class="cc-card-title">Focus &amp; Display</span>
                    <span id="cc-appear-src" class="cc-src-badge">macOS</span>
                  </div>
                  <div class="cc-tile" id="cc-focus-tile">
                    <button id="cc-focus-toggle" class="cc-toggle-icon" aria-label="Toggle Focus">☽</button>
                    <button id="cc-focus-more" class="cc-tile-body" aria-label="Focus options">
                      <span class="cc-tile-name">Focus <span class="cc-chev">›</span></span>
                      <span id="cc-focus-sub" class="cc-tile-sub">—</span>
                    </button>
                  </div>
                  <div class="cc-mini-grid">
                    <button id="cc-dark-btn" class="cc-mini-btn">◐<span>Dark</span></button>
                    <button id="cc-stage-btn" class="cc-mini-btn">⊞<span>Stage Mgr</span></button>
                    <button id="cc-lowpwr-btn" class="cc-mini-btn" disabled>⚡<span>Low Pwr</span></button>
                    <button id="cc-mute-btn" class="cc-mini-btn">🔇<span>Mute</span></button>
                  </div>
                </div>
              </div>

              <div class="cc-card cc-slider-card">
                <div class="cc-card-hdr">
                  <span class="cc-card-title">Display Brightness</span>
                  <span id="cc-bri-src" class="cc-src-badge">—</span>
                </div>
                <div class="cc-slider-row">
                  <span aria-hidden="true">☀</span>
                  <input id="cc-bri-slider" class="cc-range" type="range" min="0" max="100" step="1" value="50" aria-label="Display Brightness">
                  <span id="cc-bri-val" class="cc-slider-val">—%</span>
                </div>

                <div class="cc-card-hdr" style="margin-top:4px">
                  <span class="cc-card-title">Keyboard Backlight</span>
                  <span id="cc-kbd-src" class="cc-src-badge">—</span>
                </div>
                <div class="cc-slider-row">
                  <span aria-hidden="true">⌨</span>
                  <input id="cc-kbd-slider" class="cc-range" type="range" min="0" max="100" step="1" value="0" aria-label="Keyboard Backlight">
                  <span id="cc-kbd-val" class="cc-slider-val">—%</span>
                </div>

                <div class="cc-card-hdr" style="margin-top:4px">
                  <span class="cc-card-title">Sound Output</span>
                  <button id="cc-audio-more" class="chip-btn" style="padding:3px 8px;font-size:10px;max-width:190px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap">Speakers ›</button>
                </div>
                <div class="cc-slider-row">
                  <span aria-hidden="true">🔊</span>
                  <input id="cc-vol-slider" class="cc-range" type="range" min="0" max="100" step="1" value="50" aria-label="Sound Volume">
                  <span id="cc-vol-val" class="cc-slider-val">—%</span>
                </div>
              </div>

              <div class="cc-card">
                <div class="cc-card-hdr">
                  <span class="cc-card-title">Now Playing</span>
                  <span id="cc-media-src" class="cc-src-badge">—</span>
                </div>
                <div class="cc-media-row">
                  <div class="cc-media-art" aria-hidden="true">♪</div>
                  <div class="cc-media-meta">
                    <div id="cc-media-title" class="cc-media-title">Nothing playing</div>
                    <div id="cc-media-sub" class="cc-media-sub">HID media keys ready</div>
                  </div>
                  <div class="cc-media-ctrls">
                    <button id="cc-media-prev" class="cc-media-btn" aria-label="Previous track">◀◀</button>
                    <button id="cc-media-play" class="cc-media-btn play" aria-label="Play or pause">▶</button>
                    <button id="cc-media-next" class="cc-media-btn" aria-label="Next track">▶▶</button>
                  </div>
                </div>
              </div>

              <div class="cc-card">
                <div class="cc-card-hdr">
                  <span class="cc-card-title">Glide &amp; Menu Bar Extras</span>
                  <span class="cc-src-badge">0 B/s feed</span>
                </div>
                <div class="cc-seg-row">
                  <span class="cc-seg-label">Mac Audio Out (H3)</span>
                  <button id="cc-audio-out-btn" class="chip-btn" style="min-height:36px">Off</button>
                </div>
                <div class="cc-card-title" style="margin-top:2px">Menu Bar Extras (AX)</div>
                <div id="cc-extras-row" class="cc-extras-row">
                  <span class="cc-tile-sub">Waiting for sync…</span>
                </div>
              </div>

              <div class="cc-card">
                <div class="cc-card-hdr">
                  <span class="cc-card-title">Automation &amp; Safety</span>
                  <span id="cc-wf-badge" class="cc-src-badge">T0 / BG</span>
                </div>
                <div class="cc-mini-grid">
                  <button id="cc-wf-record-btn" class="cc-mini-btn">●<span>Record Flow</span></button>
                  <button id="cc-wf-list-btn" class="cc-mini-btn">⚡<span>Workflows</span></button>
                  <button id="cc-menu-btn" class="cc-mini-btn">☰<span>Menu Cmds</span></button>
                  <button id="cc-blackout-btn" class="cc-mini-btn" style="color:var(--danger);border-color:rgba(239,68,68,0.45)">⊘<span>Blackout</span></button>
                </div>
              </div>
            </div>
          </div>

          <div id="stats-wrap" class="hidden" aria-label="Mac system stats">
            <div class="st-card">
              <div class="st-head">
                <span id="st-host" class="st-big" style="font-size:14px">Waiting for telemetry…</span>
                <span id="st-os" class="st-pill">macOS</span>
              </div>
              <div class="st-pills">
                <span id="st-uptime" class="st-pill">Up —</span>
                <span id="st-load" class="st-pill">Load —</span>
                <span id="st-thermal" class="st-pill mint">nominal</span>
                <span id="st-battery" class="st-pill">Bat —</span>
              </div>
            </div>

            <div class="st-card">
              <div class="st-head">
                <div>
                  <span class="st-title">CPU</span>
                  <div id="st-cpu-sub" class="st-mono">User — · Sys —</div>
                </div>
                <span id="st-cpu-total" class="st-big">—%</span>
              </div>
              <canvas id="st-cpu-spark" class="st-spark"></canvas>
              <div id="st-cores" class="st-cores"></div>
            </div>

            <div class="st-card">
              <div class="st-head">
                <span class="st-title">Memory &amp; Swap</span>
                <span id="st-mem-val" class="st-mono">— / — GB</span>
              </div>
              <div class="st-mem-bar">
                <div id="st-mem-wired" class="st-mem-seg st-mem-wired"></div>
                <div id="st-mem-active" class="st-mem-seg st-mem-active"></div>
                <div id="st-mem-comp" class="st-mem-seg st-mem-comp"></div>
              </div>
              <div class="st-legend">
                <span><i class="st-dot" style="background:var(--coral)"></i><span id="st-leg-wired">W —</span></span>
                <span><i class="st-dot" style="background:var(--amber)"></i><span id="st-leg-active">A —</span></span>
                <span><i class="st-dot" style="background:#818cf8"></i><span id="st-leg-comp">C —</span></span>
                <span><i class="st-dot" style="background:var(--surface2)"></i><span id="st-leg-free">F —</span></span>
                <span id="st-swap" class="st-pill">Swap —</span>
              </div>
            </div>

            <div class="st-card">
              <div class="st-head">
                <div>
                  <span class="st-title">Network</span>
                  <div id="st-net-ts" class="st-mono">TS ↓ — · ↑ —</div>
                </div>
                <span id="st-net-en" class="st-mono" style="color:var(--paper)">↓ — · ↑ —</span>
              </div>
              <canvas id="st-net-spark" class="st-spark"></canvas>
            </div>

            <div class="st-card">
              <div class="st-head">
                <span class="st-title">Disk /</span>
                <span id="st-disk-val" class="st-mono">— / — GB</span>
              </div>
              <div class="st-bar-track"><div id="st-disk-fill" class="st-bar-fill"></div></div>
            </div>

            <div class="st-card">
              <div class="st-head">
                <span class="st-title">Glide Health</span>
                <span id="st-g-tier" class="st-mono">tier —</span>
              </div>
              <div class="st-health-grid">
                <div class="st-kv"><div class="st-kv-k">Clients</div><div id="st-g-clients" class="st-kv-v">—</div></div>
                <div class="st-kv"><div class="st-kv-k">Feed</div><div id="st-g-feed" class="st-kv-v">—</div></div>
                <div class="st-kv"><div class="st-kv-k">ABR</div><div id="st-g-abr" class="st-kv-v">—</div></div>
                <div class="st-kv"><div class="st-kv-k">STT</div><div id="st-g-stt" class="st-kv-v">—</div></div>
                <div class="st-kv"><div class="st-kv-k">Awake</div><div id="st-g-awake" class="st-kv-v">—</div></div>
                <div class="st-kv"><div class="st-kv-k">VDisp</div><div id="st-g-vdisp" class="st-kv-v">—</div></div>
                <div class="st-kv"><div class="st-kv-k">AX</div><div id="st-g-ax" class="st-kv-v">—</div></div>
                <div class="st-kv"><div class="st-kv-k">SCR</div><div id="st-g-scr" class="st-kv-v">—</div></div>
              </div>
            </div>

            <div class="st-card">
              <div class="st-head">
                <span class="st-title">Top Processes</span>
                <div id="st-proc-sort" class="seg-sm" role="tablist" aria-label="Process sort">
                  <button data-sort="cpu" class="active">CPU</button>
                  <button data-sort="mem">MEM</button>
                </div>
              </div>
              <div class="st-proc-hdr"><span>PID</span><span>Name</span><span class="st-num">CPU</span><span class="st-num">MEM</span></div>
              <div id="st-procs"></div>
            </div>
          </div>
        </main>

        <div id="toast" class="is-hidden">
          <span id="toast-main" class="toast-main"></span>
          <span id="toast-badge" class="toast-badge"></span>
          <button id="toast-action" class="toast-action hidden" type="button"></button>
        </div>

        <div id="kbd-drawer" class="hidden">
          <div class="kbd-type-row">
            <input id="type-input" type="text" placeholder="Type or Gboard voice → send to Mac…" enterkeyhint="send" autocomplete="off">
            <button id="type-send-btn" class="abtn on">Send</button>
          </div>
          <div class="kbd-keys">
            <button class="kbtn mod" data-mod="cmd">⌘</button>
            <button class="kbtn mod" data-mod="opt">⌥</button>
            <button class="kbtn mod" data-mod="ctrl">⌃</button>
            <button class="kbtn mod" data-mod="shift">⇧</button>
            <button class="kbtn" data-key="escape">Esc</button>
            <button class="kbtn" data-key="tab">Tab</button>
            <button class="kbtn" data-key="backspace">⌫</button>
            <button class="kbtn" data-key="return">↩</button>
            <button class="kbtn" data-key="left">←</button>
            <button class="kbtn" data-key="up">↑</button>
            <button class="kbtn" data-key="down">↓</button>
            <button class="kbtn" data-key="right">→</button>
          </div>
        </div>

        <section id="dictate-strip" class="hidden" aria-label="Live dictation transcript">
          <div class="dictate-hdr">
            <span id="dictate-dot" class="dictate-dot" aria-hidden="true"></span>
            <span id="dictate-status" class="dictate-status">Ready</span>
            <span id="dictate-timer" class="dictate-timer">00:00</span>
            <span id="dictate-sync" class="dictate-sync"></span>
            <div class="dictate-actions">
              <button id="dictate-stop-btn" class="dictate-act stop hidden" type="button" aria-label="Stop hands-free dictation">Stop</button>
              <button id="dictate-dismiss-btn" class="dictate-act" type="button" aria-label="Dismiss dictation transcript">×</button>
            </div>
          </div>
          <div id="dictate-body" class="dictate-body">
            <span id="dictate-committed" class="dictate-committed" aria-live="polite"></span>
            <span id="dictate-partial" class="dictate-partial"></span>
          </div>
        </section>

        <div id="mac-dock" class="hidden" aria-label="macOS Dock">
          <span class="dock-empty">Loading Dock…</span>
        </div>

        <div id="android-bar">
          <button id="dock-toggle-btn" class="abtn" title="Toggle macOS Dock">⊞ Dock</button>
          <button id="feed-toggle-btn" class="abtn on" title="Pause live feed">Pause</button>
          <button id="touch-mode-btn" class="abtn" title="Switch Direct Touch / Trackpad">Touch</button>
          <button id="drag-mode-btn" class="abtn" title="Toggle 1-finger Drag">Drag</button>
          <button id="kbd-toggle-btn" class="abtn" title="Keyboard & Modifiers">⌨</button>
          <button id="clip-get-btn" class="abtn" title="Get Mac Clipboard">Get Clip</button>
          <button id="clip-set-btn" class="abtn" title="Send Clipboard to Mac">Set Clip</button>
          <button id="vdisp-btn" class="abtn" title="Virtual Display: Off / Portrait / Landscape / Tablet">Disp</button>
          <button id="analyze-btn" class="abtn" title="Analyze Current Screen">Analyze</button>
          <a id="lock-vnc-btn" class="abtn" href="#" title="Unlock via AVNC">VNC</a>
        </div>

        <footer>
          <input id="cmd-input" type="text" placeholder="Type text to send to Mac cursor…" enterkeyhint="send" autocomplete="off">
          <button id="ptt-btn" class="dock-btn" type="button" aria-label="Hold to dictate, or tap to lock hands-free" aria-pressed="false">Hold</button>
          <button id="stop-btn" class="dock-btn" type="button" aria-label="Stop" title="Stop">■</button>
        </footer>
      </div>

      <div id="app-launcher-backdrop" class="is-hidden" role="dialog" aria-modal="true" aria-label="macOS Applications">
        <div class="launcher-search-row">
          <input id="app-launcher-search" type="search" placeholder="Search Applications &amp; Shortcuts…" autocomplete="off">
          <button id="app-launcher-close" aria-label="Close Applications">✕</button>
        </div>
        <div class="launcher-filters" role="tablist" aria-label="Application filters">
          <button class="launcher-filter-btn active" data-lfilter="all">All Apps</button>
          <button class="launcher-filter-btn" data-lfilter="running">Running</button>
          <button class="launcher-filter-btn" data-lfilter="utilities">Utilities</button>
          <button class="launcher-filter-btn" data-lfilter="shortcuts">Shortcuts</button>
        </div>
        <div id="app-launcher-grid"></div>
        <div class="launcher-footer">
          <button id="app-launcher-refresh" class="chip-btn">⟳ Refresh Index</button>
          <button id="app-launcher-stay" class="chip-btn">Stay Open: Off</button>
        </div>
      </div>

      <div id="dock-sheet-backdrop" class="is-hidden" role="dialog" aria-modal="true" aria-labelledby="dock-sheet-title">
        <div class="sheet" id="dock-sheet">
          <div class="sheet-handle"></div>
          <h3 id="dock-sheet-title">App</h3>
          <p id="dock-sheet-sub" style="margin-bottom:4px"></p>
          <div id="dock-sheet-body"></div>
          <div class="sheet-actions">
            <button id="dock-sheet-close" class="btn-deny">Close</button>
          </div>
        </div>
      </div>

      <div id="deck-sheet-backdrop" class="is-hidden" role="dialog" aria-modal="true" aria-labelledby="deck-sheet-title">
        <div class="sheet" id="deck-sheet">
          <div class="sheet-handle"></div>
          <h3 id="deck-sheet-title">Deck</h3>
          <div id="deck-sheet-body"></div>
        </div>
      </div>

      <div id="cc-sheet-backdrop" class="is-hidden" role="dialog" aria-modal="true" aria-labelledby="cc-sheet-title">
        <div class="sheet" id="cc-sheet">
          <div class="sheet-handle"></div>
          <h3 id="cc-sheet-title">Details</h3>
          <p id="cc-sheet-sub" style="margin-bottom:4px"></p>
          <div id="cc-sheet-list"></div>
          <div class="sheet-actions">
            <button id="cc-sheet-close" class="btn-deny">Close</button>
          </div>
        </div>
      </div>

      <div id="sheet-backdrop" class="is-hidden">
        <div class="sheet" id="sheet">
          <div class="sheet-handle"></div>
          <h3>Confirm action</h3>
          <p id="sheet-reason"></p>
          <code id="sheet-cmd"></code>
          <div class="sheet-actions">
            <button id="sheet-deny" class="btn-deny">Deny</button>
            <button id="sheet-allow" class="btn-allow">Allow Once</button>
          </div>
        </div>
      </div>

      <script>
      (() => {
        const $ = (id) => document.getElementById(id);
        let ws = null;
        let tier = "video";
        let lastVisualTier = "video";
        let statsSort = "cpu";
        let sysStatsCount = 0;
        let lastSysStatsAt = 0;
        let sysStatsSubscribed = false;
        let lastSysStats = null;
        let ccSubscribed = false;
        let lastCCState = null;
        let ccReqSeq = 0;
        const ccPendingRequests = new Map();
        const ccSliderSuppressUntil = { brightness: 0, kbdBrightness: 0, volume: 0 };
        const ccSliderTimers = { brightness: null, kbdBrightness: null, volume: null };
        let dockOpen = false;
        let dockCollapsedForIME = false;
        let dockState = null;
        let dockReqSeq = 0;
        const dockPendingRequests = new Map();
        let activeDockSheetApp = null;
        let appPickerOpen = false;
        let appPickerPrevTier = null;
        let appPickerFilter = "all";
        let appPickerStayOpen = false;
        let installedApps = [];
        let shortcutNames = [];
        let appPickerLoading = false;
        let audioOutEnabled = false;
        let macAudioPackets = 0;
        let macAudioGain = null;
        let macAudioNextTime = 0;
        let wfRecording = false;
        const orientationBaselines = {};
        const IME_INPUT_IDS = new Set(["cmd-input", "type-input", "app-launcher-search"]);
        const STAT_HIST_MAX = 60;
        const cpuTotalHist = [];
        const cpuSysHist = [];
        const netRxHist = [];
        const netTxHist = [];
        let keepAwake = false;
        let virtualDisplayActive = false;
        let virtualDisplayPreset = null;
        let abrBitrateKbps = 0;
        let abrRttMs = null;
        let lastPingTs = 0;
        let vncURL = null;
        let voiceMode = "dictate";
        let inputMode = "touch"; // "touch" | "trackpad" | "drag"
        let activeMods = new Set();
        let kbdOpen = false;
        let dragOriginNorm = null;
        let lastMoveSent = 0;
        let login = "";
        let appName = "Glide";
        let pendingApproval = null; // { kind: "agent_command" | "cc_action" | "dock_action", payload }
        let hasFrame = false;
        let bytesWindow = 0;
        let reconnectDelay = 1000;
        let toastTimer = null;
        let videoDecoder = null;
        let videoReady = false;
        let awaitingKeyFrame = true;
        let lastVideoConfig = null;
        let lastKeyReqMs = 0;
        let hasConnectedOnce = false;
        let preferredTier = null;

        // Zoom/pan state
        let scale = 1, panX = 0, panY = 0;
        const canvas = $("mirror");
        const ctx = canvas.getContext("2d", { alpha: false });
        const stageInner = $("stage-inner");

        function syncTopChrome() {
          const hdr = document.querySelector("header");
          if (!hdr) return;
          const b = Math.round(hdr.getBoundingClientRect().bottom);
          if (b > 0) document.documentElement.style.setProperty("--top-chrome-h", `${b}px`);
        }
        function syncAndroidBarFade() {
          const ab = $("android-bar");
          if (!ab) return;
          const atEnd = ab.scrollWidth <= ab.clientWidth + 2 || ab.scrollLeft + ab.clientWidth >= ab.scrollWidth - 4;
          ab.classList.toggle("at-end", atEnd);
        }
        $("android-bar").addEventListener("scroll", syncAndroidBarFade, { passive: true });
        let toastActionFn = null;
        $("toast-action").onclick = (e) => {
          e.stopPropagation();
          const fn = toastActionFn;
          toastActionFn = null;
          $("toast").classList.add("is-hidden");
          clearTimeout(toastTimer);
          if (fn) fn();
        };
        function showToast(main, badge = "", ms = 3200, action = null) {
          syncTopChrome();
          const tm = $("toast-main");
          if (!$("toast").classList.contains("is-hidden") && tm.textContent !== main) {
            tm.classList.add("swapping");
            setTimeout(() => { tm.textContent = main; tm.classList.remove("swapping"); }, 80);
          } else {
            tm.textContent = main;
          }
          $("toast-badge").textContent = badge;
          const ta = $("toast-action");
          if (action && action.label && typeof action.onClick === "function") {
            toastActionFn = action.onClick;
            ta.textContent = action.label;
            ta.classList.remove("hidden");
          } else {
            toastActionFn = null;
            ta.classList.add("hidden");
            ta.textContent = "";
          }
          $("toast").classList.remove("is-hidden");
          clearTimeout(toastTimer);
          if (ms > 0) toastTimer = setTimeout(() => {
            $("toast").classList.add("is-hidden");
            toastActionFn = null;
          }, ms);
        }

        function fmtBytes(b) {
          if (b < 1024) return b + " B/s";
          if (b < 1024 * 1024) return (b / 1024).toFixed(1) + " KB/s";
          return (b / (1024 * 1024)).toFixed(2) + " MB/s";
        }

        setInterval(() => {
          const who = login ? ` · ${login}` : "";
          if (tier === "paused") {
            $("meta-sub").textContent = `0 B/s · paused${who}`;
          } else {
            const tierLabel = tier === "video" ? "feed" : tier;
            const abr = (tier === "video" && abrBitrateKbps > 0)
              ? ` · ${abrBitrateKbps}k${abrRttMs !== null ? ` ${Math.round(abrRttMs)}ms` : ""}`
              : "";
            $("meta-sub").textContent = `${fmtBytes(bytesWindow)} · ${tierLabel}${abr}${who}`;
          }
          bytesWindow = 0;
        }, 1000);

        setInterval(() => {
          if (!ws || ws.readyState !== WebSocket.OPEN) return;
          const now = Date.now();
          const isLocalUSB = location.hostname === "127.0.0.1" || location.hostname === "localhost";
          const deadLimitMs = isLocalUSB ? 4500 : 9000;
          // Detect half-open silent USB-C unplugs / dropped tunnels across ALL tiers (not just video).
          if (lastMsgAt > 0 && now - lastMsgAt > deadLimitMs) {
            try { ws.close(); } catch {}
            return;
          }
          lastPingTs = now;
          send({ type: "ping", ts: lastPingTs });
          if (tier === "video" && abrBitrateKbps === 0) send({ type: "get_stats" });
        }, 2000);

        function applyTransform() {
          stageInner.style.transform = `translate(${panX}px, ${panY}px) scale(${scale})`;
          if (scale > 1.02) {
            $("zoom-reset").textContent = scale.toFixed(1) + "× · Reset";
            $("zoom-reset").classList.remove("hidden");
          } else {
            $("zoom-reset").classList.add("hidden");
          }
        }
        $("zoom-reset").onclick = () => { scale = 1; panX = 0; panY = 0; applyTransform(); };

        function fitCanvas() {
          const wrap = $("canvas-wrap").getBoundingClientRect();
          const aspect = canvas.width / Math.max(1, canvas.height);
          let w = wrap.width, h = w / aspect;
          if (h > wrap.height) { h = wrap.height; w = h * aspect; }
          canvas.style.width = Math.round(w) + "px";
          canvas.style.height = Math.round(h) + "px";
        }
        function orientationKey() {
          if (screen.orientation && screen.orientation.type) return screen.orientation.type;
          return window.innerWidth > window.innerHeight ? "landscape" : "portrait";
        }
        function syncBottomChrome() {
          syncTopChrome();
          syncAndroidBarFade();
          const dockVis = dockOpen && !dockCollapsedForIME;
          $("mac-dock").classList.toggle("hidden", !dockVis);
          $("dock-toggle-btn").classList.toggle("on", dockVis);
          const dockH = dockVis ? 60 : 0;
          const stripEl = $("dictate-strip");
          const stripH = (stripEl && !stripEl.classList.contains("hidden")) ? stripEl.offsetHeight : 0;
          const kbdH = (kbdOpen && !$("kbd-drawer").classList.contains("hidden")) ? $("kbd-drawer").offsetHeight : 0;
          document.documentElement.style.setProperty("--bottom-chrome-h", `${dockH + stripH + kbdH + 42}px`);
        }
        function evaluateIMECollapse() {
          const key = orientationKey();
          const curH = window.visualViewport ? window.visualViewport.height : window.innerHeight;
          const activeEl = document.activeElement;
          const inputFocused = activeEl && IME_INPUT_IDS.has(activeEl.id);
          if (!inputFocused) {
            if (!orientationBaselines[key] || curH >= orientationBaselines[key] - 20) {
              orientationBaselines[key] = curH;
            }
            if (dockCollapsedForIME) {
              dockCollapsedForIME = false;
              syncBottomChrome();
              fitCanvas();
            }
            return;
          }
          const base = orientationBaselines[key] || curH;
          const dropped = (base - curH) > 120;
          if (dropped !== dockCollapsedForIME) {
            dockCollapsedForIME = dropped;
            syncBottomChrome();
            fitCanvas();
          }
        }
        document.addEventListener("focusin", () => setTimeout(evaluateIMECollapse, 60));
        document.addEventListener("focusout", () => setTimeout(evaluateIMECollapse, 120));

        window.addEventListener("resize", () => { evaluateIMECollapse(); fitCanvas(); });
        if (window.visualViewport) {
          const syncVV = () => {
            const appEl = $("app");
            if (appEl && !appEl.classList.contains("hidden")) {
              appEl.style.height = Math.round(window.visualViewport.height) + "px";
            }
            evaluateIMECollapse();
            fitCanvas();
          };
          window.visualViewport.addEventListener("resize", syncVV);
        }

        function spawnRipple(cx, cy) {
          const el = document.createElement("div");
          el.className = "ripple";
          el.style.left = cx + "px";
          el.style.top = cy + "px";
          document.body.appendChild(el);
          setTimeout(() => el.remove(), 360);
        }

        function send(obj) {
          if (ws && ws.readyState === WebSocket.OPEN) ws.send(JSON.stringify(obj));
        }

        function normalizeTier(t) {
          if (t === "paused" || t === "stats" || t === "control" || t === "deck") return t;
          return "video";
        }

        function syncFeedUI() {
          const isVisual = tier === "video";
          const btn = $("feed-toggle-btn");
          if (btn) {
            btn.classList.toggle("on", isVisual);
            btn.classList.toggle("paused", tier === "paused");
            btn.textContent = tier === "paused" ? "Resume" : (isVisual ? "Pause" : "Feed");
            btn.title = isVisual ? "Pause live feed" : (tier === "paused" ? "Resume live feed" : "Return to live feed");
          }
          const emptyEl = $("empty-canvas");
          const emptyTitle = $("empty-title");
          const emptySub = $("empty-sub");
          const resumeBtn = $("resume-feed-btn");
          if (tier === "paused") {
            stageInner.classList.add("hidden");
            $("zoom-reset").classList.add("hidden");
            emptyTitle.textContent = "Feed paused · 0 B/s";
            emptySub.textContent = "Voice, focus, keyboard & Stats stay live";
            resumeBtn.classList.remove("hidden");
            emptyEl.classList.remove("hidden");
          } else {
            stageInner.classList.remove("hidden");
            resumeBtn.classList.add("hidden");
            if (isVisual) {
              if (hasFrame) {
                emptyEl.classList.add("hidden");
              } else {
                emptyTitle.textContent = "Waiting for display frame…";
                emptySub.textContent = "0 B/s when idle · password managers hidden";
                emptyEl.classList.remove("hidden");
              }
              applyTransform();
            }
          }
        }

        function sendSysStatsSub(enabled) {
          if (enabled) {
            sysStatsSubscribed = true;
            send({ type: "sys_stats", enabled: true, intervalMs: 1000, sort: statsSort });
          } else {
            sysStatsSubscribed = false;
            send({ type: "sys_stats", enabled: false });
          }
        }

        function sendCCSub(enabled) {
          if (enabled) {
            ccSubscribed = true;
            send({ type: "cc_subscribe", enabled: true });
          } else if (ccSubscribed) {
            ccSubscribed = false;
            send({ type: "cc_subscribe", enabled: false });
          }
        }

        function setTier(next, notify = true) {
          const prevTier = tier;
          tier = normalizeTier(next);
          if (tier === "video") lastVisualTier = "video";
          document.body.dataset.tier = tier;
          document.querySelectorAll(".seg button").forEach((b) => {
            const act = b.dataset.tier === tier;
            b.classList.toggle("active", act);
            b.setAttribute("aria-selected", act ? "true" : "false");
          });
          $("canvas-wrap").classList.toggle("hidden", tier === "stats" || tier === "control" || tier === "deck");
          $("deck-wrap").classList.toggle("hidden", tier !== "deck");
          $("control-wrap").classList.toggle("hidden", tier !== "control");
          $("stats-wrap").classList.toggle("hidden", tier !== "stats");
          if (tier === "video" && typeof VideoDecoder === "undefined") {
            $("empty-title").textContent = "Video feed unavailable";
            $("empty-sub").textContent = "This browser does not support WebCodecs VideoDecoder";
            $("empty-canvas").classList.remove("hidden");
          }
          if (tier !== "video") {
            if (videoDecoder) {
              try { videoDecoder.close(); } catch {}
              videoDecoder = null;
            }
            videoReady = false;
            lastVideoConfig = null;
            awaitingKeyFrame = true;
          }
          if (prevTier === "deck" && tier !== "deck") {
            Deck.onLeave();
          }
          syncFeedUI();
          if (notify) {
            preferredTier = tier;
            if (tier === "paused" || tier === "stats" || tier === "control" || tier === "deck") {
              send({ type: "mode", tier });
            } else {
              const maxWidth = Math.min(1440, Math.max(720, Math.round(window.innerWidth * Math.min(window.devicePixelRatio || 2, 2))));
              send({ type: "mode", tier: "video", maxWidth, codec: "h264", bitrate: 1500000 });
              if (prevTier === "paused" || prevTier === "stats" || prevTier === "control" || prevTier === "deck") {
                send({ type: "keyframe" });
              }
            }
          }
          if (tier === "deck") {
            Deck.onEnter();
          }
          if (prevTier === "stats" && tier !== "stats") {
            sendSysStatsSub(false);
          } else if (tier === "stats") {
            if (prevTier !== "stats" || !sysStatsSubscribed || notify) {
              sendSysStatsSub(true);
            }
            if (lastSysStats) requestAnimationFrame(() => renderSysStats(lastSysStats));
          }
          const wantCC = (tier === "control" || tier === "deck");
          const hadCC = (prevTier === "control" || prevTier === "deck");
          if (hadCC && !wantCC) {
            sendCCSub(false);
          } else if (wantCC) {
            if (!hadCC || !ccSubscribed || notify) {
              sendCCSub(true);
            }
            if (tier === "control" && lastCCState) requestAnimationFrame(() => renderCCState(lastCCState));
            if (tier === "deck" && lastCCState) Deck.onCCState(lastCCState);
          }
        }
        document.querySelectorAll(".seg button").forEach((b) => { b.onclick = () => setTier(b.dataset.tier, true); });
        $("feed-toggle-btn").onclick = () => {
          if (tier === "video") setTier("paused", true);
          else setTier(lastVisualTier || "video", true);
        };
        $("resume-feed-btn").onclick = () => setTier(lastVisualTier || "video", true);
        document.querySelectorAll("#st-proc-sort button").forEach((b) => {
          b.onclick = () => {
            statsSort = b.dataset.sort === "mem" ? "mem" : "cpu";
            document.querySelectorAll("#st-proc-sort button").forEach((x) => x.classList.toggle("active", x.dataset.sort === statsSort));
            if (tier === "stats") sendSysStatsSub(true);
          };
        });

        $("awake-btn").onclick = () => {
          keepAwake = !keepAwake;
          $("awake-btn").classList.toggle("awake", keepAwake);
          send({ type: "keep_awake", enabled: keepAwake });
        };

        $("wake-btn").onclick = () => send({ type: "wake" });
        $("stop-btn").onclick = () => {
          if (pttActive) {
            cancelDictation();
            showToast("Dictation cancelled", "", 1500);
          } else {
            send({ type: "stop" });
            showToast("Stopped.", "", 1500);
          }
        };

        // Stage 2 Android / Cross-Platform controls
        function syncInputModeBtns() {
          $("touch-mode-btn").textContent = inputMode === "trackpad" ? "Trackpad" : "Touch";
          $("touch-mode-btn").classList.toggle("on", inputMode === "trackpad");
          $("drag-mode-btn").classList.toggle("on", inputMode === "drag");
        }
        $("touch-mode-btn").onclick = () => {
          inputMode = inputMode === "trackpad" ? "touch" : "trackpad";
          syncInputModeBtns();
          showToast(inputMode === "trackpad" ? "Trackpad cursor mode" : "Direct touch mode", "", 1200);
        };
        $("drag-mode-btn").onclick = () => {
          inputMode = inputMode === "drag" ? "touch" : "drag";
          syncInputModeBtns();
          showToast(inputMode === "drag" ? "Drag gesture armed" : "Drag off", "", 1200);
        };
        function setKbdOpen(open) {
          kbdOpen = !!open;
          $("kbd-drawer").classList.toggle("hidden", !kbdOpen);
          $("kbd-toggle-btn").classList.toggle("on", kbdOpen);
          if (kbdOpen) history.pushState({ glideDrawer: "kbd" }, "");
          syncBottomChrome();
          fitCanvas();
        }
        $("kbd-toggle-btn").onclick = () => setKbdOpen(!kbdOpen);

        function sendTypeInput() {
          const val = $("type-input").value;
          if (!val) return;
          $("type-input").value = "";
          send({ type: "type_text", text: val });
          showToast(`Typed ${val.length} chars`, "direct", 1600);
        }
        $("type-send-btn").onclick = sendTypeInput;
        $("type-input").addEventListener("keydown", (e) => {
          if (e.key === "Enter") { e.preventDefault(); sendTypeInput(); }
        });

        document.querySelectorAll(".kbtn.mod").forEach((btn) => {
          btn.onclick = () => {
            const m = btn.dataset.mod;
            if (activeMods.has(m)) activeMods.delete(m); else activeMods.add(m);
            btn.classList.toggle("on", activeMods.has(m));
          };
        });
        document.querySelectorAll(".kbtn[data-key]").forEach((btn) => {
          btn.onclick = () => {
            const k = btn.dataset.key;
            const chord = activeMods.size ? [...activeMods, k].join("+") : k;
            send({ type: "key", chord });
            activeMods.clear();
            document.querySelectorAll(".kbtn.mod").forEach((m) => m.classList.remove("on"));
          };
        });

        $("clip-get-btn").onclick = () => send({ type: "clipboard_get" });
        $("clip-set-btn").onclick = async () => {
          let txt = "";
          try {
            if (navigator.clipboard && navigator.clipboard.readText) {
              txt = await navigator.clipboard.readText();
            }
          } catch {}
          if (!txt) txt = window.prompt("Text to copy to Mac clipboard:") || "";
          if (txt) send({ type: "clipboard_set", text: txt });
        };
        const VDISP_CYCLE = ["off", "compactLandscape", "portraitPhone", "tabletLandscape"];
        const VDISP_LABELS = { off: "Disp", compactLandscape: "Disp L", portraitPhone: "Disp P", tabletLandscape: "Disp T" };
        const VDISP_NAMES = { off: "Off", compactLandscape: "Landscape", portraitPhone: "Portrait", tabletLandscape: "Tablet" };
        function syncVDispBtn() {
          const btn = $("vdisp-btn");
          if (!btn) return;
          btn.classList.toggle("on", virtualDisplayActive);
          const key = (virtualDisplayActive && virtualDisplayPreset) ? virtualDisplayPreset : "off";
          btn.textContent = VDISP_LABELS[key] || (virtualDisplayActive ? "Disp On" : "Disp");
        }
        $("vdisp-btn").onclick = () => {
          const cur = (virtualDisplayActive && virtualDisplayPreset) ? virtualDisplayPreset : "off";
          const idx = VDISP_CYCLE.indexOf(cur);
          const next = VDISP_CYCLE[(idx + 1) % VDISP_CYCLE.length];
          if (next === "off") {
            send({ type: "virtual_display", enabled: false });
          } else {
            send({ type: "virtual_display", enabled: true, preset: next });
          }
        };

        $("analyze-btn").onclick = () => {
          send({ type: "analyze" });
          showToast("Analyzing screen…", "AX/OCR", 0);
        };
        $("lock-vnc-btn").onclick = (e) => {
          if (!/^vnc:\/\//i.test(vncURL || "")) { e.preventDefault(); showToast("No vnc:// URL reported by Mac", "info", 2400); return; }
          if (window.GlideAndroid && window.GlideAndroid.openVNC) {
            e.preventDefault();
            window.GlideAndroid.openVNC(vncURL);
          }
        };

        // Android Back button & browser popstate bridge
        window.glideBack = () => {
          if (!$("deck-sheet-backdrop").classList.contains("is-hidden")) {
            Deck.closeSheet(); return true;
          }
          if (!$("dock-sheet-backdrop").classList.contains("is-hidden")) {
            hideDockSheet(); return true;
          }
          if (!$("app-launcher-backdrop").classList.contains("is-hidden")) {
            closeAppLauncher(); return true;
          }
          if (!$("cc-sheet-backdrop").classList.contains("is-hidden")) {
            hideCCSheet(); return true;
          }
          if (!$("sheet-backdrop").classList.contains("is-hidden")) {
            denyApproval(); return true;
          }
          if (kbdOpen) { setKbdOpen(false); return true; }
          if (typeof Deck !== "undefined" && Deck.isEditing()) { Deck.setEditMode(false); return true; }
          if (typeof Deck !== "undefined" && Deck.isDocked()) { Deck.setDocked(false, true); return true; }
          send({ type: "key", chord: "escape" });
          return true;
        };
        window.addEventListener("popstate", () => {
          if (!$("deck-sheet-backdrop").classList.contains("is-hidden")) { Deck.closeSheet(); }
          else if (!$("dock-sheet-backdrop").classList.contains("is-hidden")) { hideDockSheet(); }
          else if (!$("app-launcher-backdrop").classList.contains("is-hidden")) { closeAppLauncher(); }
          else if (!$("cc-sheet-backdrop").classList.contains("is-hidden")) { hideCCSheet(); }
          else if (!$("sheet-backdrop").classList.contains("is-hidden")) { denyApproval(); }
          else if (kbdOpen) { kbdOpen = false; $("kbd-drawer").classList.add("hidden"); $("kbd-toggle-btn").classList.remove("on"); syncBottomChrome(); fitCanvas(); }
          else if (typeof Deck !== "undefined" && Deck.isEditing()) { Deck.setEditMode(false); }
          else if (typeof Deck !== "undefined" && Deck.isDocked()) { Deck.setDocked(false, false); }
        });

        // Hardware Bluetooth keyboard pass-through (Meta->cmd, Alt->opt)
        document.addEventListener("keydown", (e) => {
          if (typeof Deck !== "undefined" && Deck.handleCaptureKeydown(e)) return;
          if (!$("deck-sheet-backdrop").classList.contains("is-hidden")) {
            if (e.key === "Escape") { e.preventDefault(); Deck.closeSheet(); }
            return;
          }
          const tag = (e.target && e.target.tagName) ? e.target.tagName.toLowerCase() : "";
          if (tag === "input" || tag === "textarea" || tag === "select") return;
          if (e.key === "Escape" && typeof Deck !== "undefined" && Deck.isEditing()) {
            e.preventDefault();
            Deck.setEditMode(false);
            return;
          }
          if (e.key === "Escape" && typeof Deck !== "undefined" && Deck.isDocked()) {
            e.preventDefault();
            Deck.setDocked(false, true);
            return;
          }
          if (!ws || ws.readyState !== WebSocket.OPEN) return;
          const mods = [];
          if (e.metaKey) mods.push("cmd");
          if (e.altKey) mods.push("opt");
          if (e.ctrlKey) mods.push("ctrl");
          if (e.shiftKey) mods.push("shift");
          const keyMap = { Escape: "escape", Enter: "return", Tab: "tab", Backspace: "backspace", ArrowLeft: "left", ArrowRight: "right", ArrowUp: "up", ArrowDown: "down", " ": "space" };
          const mapped = keyMap[e.key] || (e.key.length === 1 ? e.key.toLowerCase() : "");
          if (!mapped) return;
          if (mods.length || keyMap[e.key]) {
            e.preventDefault();
            send({ type: "key", chord: [...mods, mapped].join("+") });
          }
        });

        $("cmd-input").addEventListener("keydown", (e) => {
          if (e.key === "Enter") {
            const text = $("cmd-input").value.trim();
            if (!text) return;
            $("cmd-input").value = "";
            $("cmd-input").blur();
            send({ type: "type_text", text });
            showToast(`Typed ${text.length} chars`, "direct", 1600);
          }
        });

        function showApproval(cmd, reason, approvalId = null) {
          pendingApproval = { kind: "agent_command", payload: { command: cmd, approvalId } };
          $("sheet-cmd").textContent = cmd;
          $("sheet-reason").textContent = reason || "Requires confirmation.";
          $("sheet").style.transform = "";
          $("sheet-backdrop").classList.remove("is-hidden");
        }
        function showActionConfirm(kind, payload, label, reason) {
          pendingApproval = { kind, payload };
          $("sheet-cmd").textContent = label;
          $("sheet-reason").textContent = reason || "This action requires explicit confirmation.";
          $("sheet").style.transform = "";
          $("sheet-backdrop").classList.remove("is-hidden");
        }
        function hideApproval() {
          pendingApproval = null;
          $("sheet").style.transform = "";
          $("sheet-backdrop").classList.add("is-hidden");
        }
        function denyApproval() {
          // Only agent commands increment SafetyGate.recordDenial() (3-denial kill switch).
          if (pendingApproval && pendingApproval.kind === "agent_command") {
            send({ type: "deny" });
          }
          hideApproval();
        }
        // Momentum-based swipe-to-dismiss with damped upward resistance
        let sDragY = null, sDragT = 0;
        const sheetEl = $("sheet");
        sheetEl.addEventListener("pointerdown", (e) => {
          if (e.target.tagName === "BUTTON" || sDragY !== null) return;
          sDragY = e.clientY; sDragT = performance.now();
          sheetEl.classList.add("dragging");
          sheetEl.setPointerCapture(e.pointerId);
        });
        sheetEl.addEventListener("pointermove", (e) => {
          if (sDragY === null) return;
          let dy = e.clientY - sDragY;
          if (dy < 0) dy = -Math.pow(Math.abs(dy), 0.72); // damped upward resistance
          sheetEl.style.transform = `translateY(${dy}px)`;
        });
        sheetEl.addEventListener("pointerup", (e) => {
          if (sDragY === null) return;
          const dy = e.clientY - sDragY;
          const vel = Math.abs(dy) / Math.max(1, performance.now() - sDragT);
          sDragY = null;
          sheetEl.classList.remove("dragging");
          if (dy > 0 && (dy >= 80 || vel > 0.11)) {
            denyApproval();
          } else {
            sheetEl.style.transform = "";
          }
        });
        $("sheet-deny").onclick = () => denyApproval();
        $("sheet-allow").onclick = () => {
          const pending = pendingApproval;
          hideApproval();
          if (!pending) return;
          if (pending.kind === "agent_command" && pending.payload.command) {
            const msg = { type: "approve", command: pending.payload.command };
            if (pending.payload.approvalId) msg.approvalId = pending.payload.approvalId;
            send(msg);
          } else if (pending.kind === "cc_action") {
            sendCCAction(pending.payload.module, pending.payload.action, pending.payload.value, true, null, pending.payload.approvalId || null);
          } else if (pending.kind === "dock_action") {
            sendDockAction(pending.payload, true, pending.payload.approvalId || null);
          } else if (pending.kind === "deck_action") {
            Deck.confirmAction(pending.payload);
          } else if (pending.kind === "blackout") {
            send({ type: "blackout", clearClipboard: true });
          }
        };

        // --- macOS Control Center UI & Sync (Next-Phase B) ---
        function hideCCSheet() {
          $("cc-sheet-backdrop").classList.add("is-hidden");
        }
        $("cc-sheet-close").onclick = () => hideCCSheet();
        $("cc-sheet-backdrop").addEventListener("click", (e) => {
          if (e.target === $("cc-sheet-backdrop")) hideCCSheet();
        });

        function openCCSheet(title, subtitle, items) {
          $("cc-sheet-title").textContent = title;
          $("cc-sheet-sub").textContent = subtitle || "";
          const frag = document.createDocumentFragment();
          if (!items || !items.length) {
            const p = document.createElement("div");
            p.className = "cc-sheet-empty";
            p.textContent = subtitle || "No options available.";
            frag.appendChild(p);
          } else {
            for (const it of items) {
              const btn = document.createElement("button");
              btn.className = "cc-sheet-item" + (it.active ? " active" : "");
              const lbl = document.createElement("span");
              lbl.textContent = it.label;
              const badge = document.createElement("span");
              badge.className = "cc-src-badge";
              badge.textContent = it.badge || "";
              btn.appendChild(lbl);
              if (it.badge) btn.appendChild(badge);
              btn.onclick = () => { if (it.onClick) it.onClick(); };
              frag.appendChild(btn);
            }
          }
          $("cc-sheet-list").replaceChildren(frag);
          $("cc-sheet-backdrop").classList.remove("is-hidden");
        }

        function sendCCAction(module, action, value, confirmed = false, tileId = null, approvalId = null) {
          const reqId = `cc-${Date.now()}-${++ccReqSeq}`;
          const payload = { module, action, confirmed };
          if (value !== undefined) payload.value = value;
          if (approvalId) payload.approvalId = approvalId;
          ccPendingRequests.set(reqId, { module, action, value, tileId });
          if (tileId && $(tileId)) {
            $(tileId).classList.add("pending");
            setTimeout(() => { if ($(tileId)) $(tileId).classList.remove("pending"); }, 1600);
          }
          send({ type: "cc_action", reqId, ...payload });
        }

        function syncRangeVisual(el, pct) {
          const clamped = Math.max(0, Math.min(100, Math.round(pct)));
          el.value = String(clamped);
          el.style.setProperty("--slider-progress", `${clamped}%`);
          el.setAttribute("aria-valuetext", `${clamped}%`);
        }

        function bindCCSlider(inputId, valId, moduleKey) {
          const el = $(inputId);
          const valEl = $(valId);
          if (!el) return;
          const sendVal = (rawPct) => {
            const v = Math.max(0, Math.min(1, Number(rawPct) / 100));
            sendCCAction(moduleKey, "set", Number(v.toFixed(2)), false);
          };
          el.addEventListener("input", () => {
            const pct = Math.max(0, Math.min(100, Number(el.value)));
            el.style.setProperty("--slider-progress", `${pct}%`);
            el.setAttribute("aria-valuetext", `${Math.round(pct)}%`);
            valEl.textContent = `${Math.round(pct)}%`;
            ccSliderSuppressUntil[moduleKey] = Date.now() + 250;
            if (!ccSliderTimers[moduleKey]) {
              ccSliderTimers[moduleKey] = setTimeout(() => {
                ccSliderTimers[moduleKey] = null;
                sendVal(el.value);
              }, 65);
            }
          });
          const commit = () => {
            if (ccSliderTimers[moduleKey]) {
              clearTimeout(ccSliderTimers[moduleKey]);
              ccSliderTimers[moduleKey] = null;
            }
            ccSliderSuppressUntil[moduleKey] = Date.now() + 250;
            sendVal(el.value);
          };
          el.addEventListener("change", commit);
          el.addEventListener("pointerup", commit);
        }
        bindCCSlider("cc-bri-slider", "cc-bri-val", "brightness");
        bindCCSlider("cc-kbd-slider", "cc-kbd-val", "kbdBrightness");
        bindCCSlider("cc-vol-slider", "cc-vol-val", "volume");

        function renderCCState(msg) {
          if (!msg || !msg.modules) return;
          const m = msg.modules;
          const macState = msg.macState || "awake";
          $("cc-mac-state").textContent = macState;
          $("cc-awake-btn").classList.toggle("on", keepAwake);
          if ($("cc-awake-lbl")) $("cc-awake-lbl").textContent = keepAwake ? "Awake: On" : "Awake: Off";
          $("cc-vdisp-btn").textContent = virtualDisplayActive ? `🖥 VDisp: ${VDISP_NAMES[virtualDisplayPreset] || "On"}` : "🖥 VDisp: Off";
          $("cc-vdisp-btn").classList.toggle("on", virtualDisplayActive);

          const wifi = m.wifi || {};
          $("cc-wifi-toggle").classList.toggle("on", !!wifi.power);
          $("cc-wifi-sub").textContent = wifi.power ? (wifi.ssid || "On") : "Off";

          const bt = m.bluetooth || {};
          $("cc-bt-toggle").classList.toggle("on", !!bt.power);
          $("cc-bt-sub").textContent = bt.power ? `${bt.connectedCount || 0} connected` : "Off";

          const ad = m.airdrop || {};
          $("cc-airdrop-toggle").classList.toggle("on", !!ad.supported && ad.mode !== "off");
          $("cc-airdrop-sub").textContent = ad.supported ? (ad.mode || "Ready") : "Shortcut req.";

          const focus = m.focus || {};
          $("cc-focus-toggle").classList.toggle("amber", !!focus.active);
          $("cc-focus-sub").textContent = focus.active ? focus.active : (focus.supported ? "Off" : "Shortcut req.");

          const app = m.appearance || {};
          $("cc-dark-btn").classList.toggle("on", !!app.dark);
          $("cc-stage-btn").classList.toggle("on", !!app.stageManager);
          $("cc-lowpwr-btn").classList.toggle("on", !!app.lowPower);
          $("cc-appear-src").textContent = macState === "locked" ? "locked" : (app.dark ? "Dark" : "Light");

          const now = Date.now();
          const bri = m.brightness || {};
          $("cc-bri-src").textContent = bri.source || "—";
          $("cc-bri-slider").disabled = !bri.supported || macState === "locked";
          if (now >= ccSliderSuppressUntil.brightness) {
            const pct = Math.round((Number(bri.value) || 0) * 100);
            syncRangeVisual($("cc-bri-slider"), pct);
            $("cc-bri-val").textContent = bri.supported ? `${pct}%` : "N/A";
          }

          const kbd = m.kbdBrightness || {};
          $("cc-kbd-src").textContent = kbd.source || "—";
          $("cc-kbd-slider").disabled = !kbd.supported || macState === "locked";
          if (now >= ccSliderSuppressUntil.kbdBrightness) {
            const pct = Math.round((Number(kbd.value) || 0) * 100);
            syncRangeVisual($("cc-kbd-slider"), pct);
            $("cc-kbd-val").textContent = kbd.supported ? `${pct}%` : "N/A";
          }

          const snd = m.sound || {};
          $("cc-mute-btn").classList.toggle("on", !!snd.muted);
          $("cc-audio-more").textContent = `${snd.device || "Speakers"} ›`;
          $("cc-vol-slider").disabled = !snd.supported || macState === "locked";
          if (now >= ccSliderSuppressUntil.volume) {
            const pct = Math.round((Number(snd.volume) || 0) * 100);
            syncRangeVisual($("cc-vol-slider"), pct);
            $("cc-vol-val").textContent = snd.muted ? "Mute" : (snd.supported ? `${pct}%` : "N/A");
          }

          const media = m.media || {};
          $("cc-media-src").textContent = media.source || "—";
          $("cc-media-title").textContent = media.title || (media.playing ? "Playing media" : "Nothing playing");
          $("cc-media-sub").textContent = [media.artist, media.app].filter(Boolean).join(" · ") || "HID media keys ready";
          $("cc-media-play").textContent = media.playing ? "❚❚" : "▶";

          const extras = Array.isArray(m.menuExtras) ? m.menuExtras : [];
          const exFrag = document.createDocumentFragment();
          if (!extras.length) {
            const span = document.createElement("span");
            span.className = "cc-tile-sub";
            span.textContent = macState === "locked" ? "Unavailable while locked." : "No AX menu extras exposed.";
            exFrag.appendChild(span);
          } else {
            for (const ex of extras) {
              const btn = document.createElement("button");
              btn.className = "chip-btn";
              btn.style.minHeight = "36px";
              btn.textContent = ex.title;
              btn.onclick = () => sendCCAction("menuExtra", "press", ex.id, false);
              exFrag.appendChild(btn);
            }
          }
          $("cc-extras-row").replaceChildren(exFrag);
        }

        // Control Center button bindings
        $("cc-lock-btn").onclick = () => sendCCAction("lock", "toggle", true, false);
        $("cc-sleep-btn").onclick = () => sendCCAction("sleep", "toggle", true, false);
        $("cc-awake-btn").onclick = () => { keepAwake = !keepAwake; send({ type: "keep_awake", enabled: keepAwake }); };
        $("cc-vdisp-btn").onclick = () => { $("vdisp-btn").click(); };
        $("cc-refresh-btn").onclick = () => { sendCCSub(true); showToast("Synced Control Center", "", 1400); };
        $("cc-wifi-toggle").onclick = () => sendCCAction("wifi", "toggle", undefined, false, "cc-wifi-tile");
        $("cc-wifi-more").onclick = () => {
          const wifi = (lastCCState && lastCCState.modules && lastCCState.modules.wifi) || {};
          openCCSheet("Wi-Fi", wifi.ssidRedacted ? "SSID hidden (grant Location Services on Mac)." : `Current: ${wifi.ssid || "—"} (${wifi.rssi || 0} dBm)`, [
            { label: wifi.power ? "Turn Wi-Fi Off" : "Turn Wi-Fi On", badge: wifi.selfLockoutRisk ? "lockout risk" : "CoreWLAN", onClick: () => { hideCCSheet(); sendCCAction("wifi", "toggle", undefined, false, "cc-wifi-tile"); } },
            { label: "Scan Nearby Networks", badge: "CoreWLAN", onClick: () => { sendCCAction("wifi", "scan", undefined, false); showToast("Scanning Wi-Fi…", "", 1800); } },
          ]);
        };
        $("cc-bt-toggle").onclick = () => sendCCAction("bluetooth", "toggle", undefined, false, "cc-bt-tile");
        $("cc-bt-more").onclick = () => {
          const bt = (lastCCState && lastCCState.modules && lastCCState.modules.bluetooth) || {};
          const devs = Array.isArray(bt.devices) ? bt.devices : [];
          openCCSheet("Bluetooth Devices", bt.canTogglePower ? "Paired peripherals" : "Install 'Glide Bluetooth' Shortcut for radio toggle.", devs.map((d) => ({
            label: d.name || d.address,
            badge: d.connected ? "Connected" : "Connect",
            active: !!d.connected,
            onClick: () => { sendCCAction("bluetooth", d.connected ? "disconnect" : "connect", d.address, false); hideCCSheet(); },
          })));
        };
        $("cc-airdrop-toggle").onclick = () => sendCCAction("airdrop", "toggle", "contacts", false, "cc-airdrop-tile");
        $("cc-airdrop-more").onclick = () => {
          openCCSheet("AirDrop", "Uses 'Glide AirDrop' Shortcut.", [
            { label: "Contacts Only", badge: "Shortcut", onClick: () => { sendCCAction("airdrop", "set", "contacts", false); hideCCSheet(); } },
            { label: "Everyone (10 min)", badge: "Shortcut", onClick: () => { sendCCAction("airdrop", "set", "everyone", false); hideCCSheet(); } },
            { label: "Receiving Off", badge: "Shortcut", onClick: () => { sendCCAction("airdrop", "set", "off", false); hideCCSheet(); } },
          ]);
        };
        $("cc-focus-toggle").onclick = () => sendCCAction("focus", "toggle", undefined, false, "cc-focus-tile");
        $("cc-focus-more").onclick = () => {
          openCCSheet("Focus", "Uses 'Glide Focus' Shortcut.", [
            { label: "Toggle Do Not Disturb", badge: "Shortcut", onClick: () => { sendCCAction("focus", "set", "Do Not Disturb", false); hideCCSheet(); } },
            { label: "Work Focus", badge: "Shortcut", onClick: () => { sendCCAction("focus", "set", "Work", false); hideCCSheet(); } },
            { label: "Turn Focus Off", badge: "Shortcut", onClick: () => { sendCCAction("focus", "set", "off", false); hideCCSheet(); } },
          ]);
        };
        $("cc-dark-btn").onclick = () => sendCCAction("appearance", "toggle", undefined, false);
        $("cc-stage-btn").onclick = () => sendCCAction("stageManager", "toggle", undefined, false);
        $("cc-mute-btn").onclick = () => sendCCAction("mute", "toggle", undefined, false);
        $("cc-audio-more").onclick = () => {
          const snd = (lastCCState && lastCCState.modules && lastCCState.modules.sound) || {};
          const devs = Array.isArray(snd.devices) ? snd.devices : [];
          openCCSheet("Sound Output", "CoreAudio output routing", devs.map((d) => ({
            label: d.name,
            badge: d.isDefault ? "Active" : "Select",
            active: !!d.isDefault,
            onClick: () => { sendCCAction("audioDevice", "set", d.id, false); hideCCSheet(); },
          })));
        };
        $("cc-media-prev").onclick = () => sendCCAction("media", "previous", undefined, false);
        $("cc-media-play").onclick = () => sendCCAction("media", "playpause", undefined, false);
        $("cc-media-next").onclick = () => sendCCAction("media", "next", undefined, false);

        $("cc-audio-out-btn").onclick = async () => {
          const next = !audioOutEnabled;
          if (next) {
            try {
              if (!audioCtx) audioCtx = new (window.AudioContext || window.webkitAudioContext)();
              if (audioCtx.state === "suspended") await audioCtx.resume();
              if (!macAudioGain) {
                macAudioGain = audioCtx.createGain();
                macAudioGain.gain.value = pttActive ? 0.05 : 1.0;
                macAudioGain.connect(audioCtx.destination);
              }
            } catch {}
          }
          send({ type: "audio_out", enabled: next });
        };

        function setMacAudioDuck(ducked) {
          if (macAudioGain && audioCtx) {
            try { macAudioGain.gain.setTargetAtTime(ducked ? 0.05 : 1.0, audioCtx.currentTime, 0.02); }
            catch { macAudioGain.gain.value = ducked ? 0.05 : 1.0; }
          }
        }

        function handleMacAudioPacket(buf) {
          if (!audioOutEnabled || !audioCtx || !macAudioGain || buf.byteLength <= 5) return;
          const u8 = new Uint8Array(buf);
          const codec = u8[1];
          if (codec !== 0x01) return; // PCM16 LE mono
          const sr = (u8[2] << 8) | u8[3];
          const ch = u8[4] || 1;
          const sampleCount = Math.floor((u8.byteLength - 5) / 2);
          if (sampleCount <= 0 || sr < 8000 || ch !== 1) return;
          macAudioPackets++;
          const ab = audioCtx.createBuffer(1, sampleCount, sr);
          const out = ab.getChannelData(0);
          const dv = new DataView(buf, 5, sampleCount * 2);
          for (let i = 0; i < sampleCount; i++) {
            out[i] = dv.getInt16(i * 2, true) / 32768.0;
          }
          const src = audioCtx.createBufferSource();
          src.buffer = ab;
          src.connect(macAudioGain);
          const now = audioCtx.currentTime;
          if (macAudioNextTime < now || macAudioNextTime - now > 0.25) {
            macAudioNextTime = now + 0.06;
          }
          src.start(macAudioNextTime);
          macAudioNextTime += ab.duration;
        }

        $("cc-wf-record-btn").onclick = () => {
          if (!wfRecording) {
            send({ type: "workflow_record", action: "start" });
          } else {
            const name = window.prompt("Save recorded workflow as (blank to discard):", "");
            send({ type: "workflow_record", action: "stop", name: (name || "").trim() });
          }
        };
        $("cc-wf-list-btn").onclick = () => send({ type: "workflow_record", action: "list" });
        $("cc-menu-btn").onclick = () => send({ type: "menu_tree" });
        $("cc-blackout-btn").onclick = () => {
          showActionConfirm(
            "blackout",
            { clearClipboard: true },
            "PRIVACY BLACKOUT",
            "Stops agent & audio, pauses capture, clears Mac clipboard, and locks the Mac immediately."
          );
        };

        // --- macOS-Style Collapsible Dock & Application Selection Window (Next-Phase C) ---
        function setDockOpen(open) {
          dockOpen = !!open;
          syncBottomChrome();
          fitCanvas();
          if (dockOpen && !dockState) send({ type: "dock_get" });
        }
        $("dock-toggle-btn").onclick = () => setDockOpen(!dockOpen);

        // Upward swipe on #android-bar reveals #mac-dock cleanly.
        let abSwipeY = null;
        $("android-bar").addEventListener("pointerdown", (e) => { abSwipeY = e.clientY; });
        $("android-bar").addEventListener("pointerup", (e) => {
          if (abSwipeY !== null && abSwipeY - e.clientY > 28 && !dockOpen) setDockOpen(true);
          else if (abSwipeY !== null && e.clientY - abSwipeY > 28 && dockOpen) setDockOpen(false);
          abSwipeY = null;
        });

        function appIconURL(app) {
          return `/api/app-icon?bundleId=${encodeURIComponent(app.bundleId)}&size=96&v=${encodeURIComponent(app.iconVer || "1")}`;
        }

        function sendDockAction(payload, confirmed = false, approvalId = null) {
          const reqId = `dk-${Date.now()}-${++dockReqSeq}`;
          dockPendingRequests.set(reqId, payload);
          const msg = { type: "dock_action", reqId, ...payload, confirmed };
          if (approvalId) msg.approvalId = approvalId;
          send(msg);
        }

        function attachLongPress(el, onTap, onLongPress) {
          let timer = null, startX = 0, startY = 0, fired = false, cancelled = false;
          el.addEventListener("pointerdown", (e) => {
            fired = false; cancelled = false; startX = e.clientX; startY = e.clientY;
            try { el.setPointerCapture(e.pointerId); } catch {}
            timer = setTimeout(() => { fired = true; timer = null; onLongPress(); }, 420);
          });
          el.addEventListener("pointermove", (e) => {
            if (Math.abs(e.clientX - startX) > 10 || Math.abs(e.clientY - startY) > 10) {
              cancelled = true;
              if (timer) { clearTimeout(timer); timer = null; }
            }
          });
          const cancel = () => {
            cancelled = true;
            if (timer) { clearTimeout(timer); timer = null; }
          };
          el.addEventListener("pointercancel", cancel);
          el.addEventListener("pointerup", () => {
            if (timer) { clearTimeout(timer); timer = null; }
            if (!fired && !cancelled) onTap();
          });
        }

        function buildDockIconEl(app, fallbackGlyph) {
          const wrap = document.createElement("div");
          wrap.className = "dock-icon";
          if (app && app.bundleId) {
            const img = document.createElement("img");
            img.className = "dock-icon";
            img.alt = "";
            img.loading = "lazy";
            img.decoding = "async";
            img.src = appIconURL(app);
            img.onerror = () => {
              wrap.textContent = (app.name || "?").slice(0, 1).toUpperCase();
              if (img.parentNode) img.parentNode.replaceChild(wrap, img);
            };
            return img;
          }
          wrap.textContent = fallbackGlyph || "⊞";
          return wrap;
        }

        function renderDock(state) {
          if (!state) return;
          dockState = state;
          const dockEl = $("mac-dock");
          const frag = document.createDocumentFragment();
          const seen = new Set();
          const pinned = Array.isArray(state.pinned) ? state.pinned : [];
          const running = Array.isArray(state.running) ? state.running : [];
          const recent = Array.isArray(state.recent) ? state.recent : [];
          const folders = Array.isArray(state.folders) ? state.folders : [];

          const addAppBtn = (app, cls) => {
            if (!app || !app.bundleId || seen.has(app.bundleId)) return;
            seen.add(app.bundleId);
            const btn = document.createElement("button");
            btn.className = `dock-item ${cls}` + (app.active ? " active" : app.running ? " running" : "");
            btn.title = app.name;
            btn.setAttribute("aria-label", app.name);
            btn.appendChild(buildDockIconEl(app));
            const dot = document.createElement("span");
            dot.className = "dock-dot";
            btn.appendChild(dot);
            attachLongPress(
              btn,
              () => {
                sendDockAction({ action: "focus_or_open", bundleId: app.bundleId, name: app.name });
                if (tier === "control" || tier === "stats") setTier(lastVisualTier || "video", true);
              },
              () => openDockAppSheet(app)
            );
            frag.appendChild(btn);
          };

          for (const a of pinned) addAppBtn(a, "pinned");
          for (const a of running) addAppBtn(a, "running");

          const unshownRecents = recent.filter((r) => r && r.bundleId && !seen.has(r.bundleId));
          if (unshownRecents.length) {
            const sep = document.createElement("div");
            sep.className = "dock-sep";
            frag.appendChild(sep);
            for (const r of unshownRecents.slice(0, 6)) addAppBtn(r, "recent");
          }

          const sep2 = document.createElement("div");
          sep2.className = "dock-sep";
          frag.appendChild(sep2);

          for (const f of folders.slice(0, 3)) {
            const btn = document.createElement("button");
            btn.className = "dock-item";
            btn.title = f.name;
            btn.setAttribute("aria-label", f.name);
            btn.appendChild(buildDockIconEl(null, "📁"));
            const dot = document.createElement("span");
            dot.className = "dock-dot";
            btn.appendChild(dot);
            btn.onclick = () => {
              sendDockAction({ action: "open", name: f.id });
              if (tier === "control" || tier === "stats") setTier(lastVisualTier || "video", true);
            };
            frag.appendChild(btn);
          }

          const gridBtn = document.createElement("button");
          gridBtn.id = "dock-apps-btn";
          gridBtn.className = "dock-item";
          gridBtn.title = "Applications";
          gridBtn.setAttribute("aria-label", "Open Applications");
          gridBtn.appendChild(buildDockIconEl(null, "⊞"));
          const gDot = document.createElement("span");
          gDot.className = "dock-dot";
          gridBtn.appendChild(gDot);
          gridBtn.onclick = () => openAppLauncher();
          frag.appendChild(gridBtn);

          dockEl.replaceChildren(frag);
        }

        function hideDockSheet() {
          activeDockSheetApp = null;
          $("dock-sheet-backdrop").classList.add("is-hidden");
        }
        $("dock-sheet-close").onclick = () => hideDockSheet();
        $("dock-sheet-backdrop").addEventListener("click", (e) => {
          if (e.target === $("dock-sheet-backdrop")) hideDockSheet();
        });

        function openDockAppSheet(app, windowsList = null) {
          activeDockSheetApp = app;
          $("dock-sheet-title").textContent = app.name || app.bundleId;
          $("dock-sheet-sub").textContent = app.running ? "Running · Windows & Controls" : "App Actions";
          const body = $("dock-sheet-body");
          const frag = document.createDocumentFragment();

          if (app.running && windowsList === null) {
            const p = document.createElement("div");
            p.className = "cc-sheet-empty";
            p.textContent = "Loading open windows…";
            frag.appendChild(p);
            send({ type: "dock_windows", reqId: `dw-${Date.now()}`, pid: app.pid || 0, bundleId: app.bundleId });
          } else if (Array.isArray(windowsList) && windowsList.length) {
            for (const w of windowsList) {
              const wb = document.createElement("button");
              wb.className = "cc-sheet-item";
              const wl = document.createElement("span");
              wl.textContent = w.title + (w.minimized ? " (min)" : "");
              const badge = document.createElement("span");
              badge.className = "cc-src-badge";
              badge.textContent = "Raise";
              wb.appendChild(wl); wb.appendChild(badge);
              wb.onclick = () => {
                sendDockAction({ action: "raise_window", pid: app.pid || 0, bundleId: app.bundleId, windowIndex: w.index });
                hideDockSheet();
                if (appPickerOpen) closeAppLauncher();
              };
              frag.appendChild(wb);
            }
          }

          if (app.running) {
            const tileGrid = document.createElement("div");
            tileGrid.className = "dock-tile-grid";
            const layouts = [["left", "Left"], ["right", "Right"], ["maximize", "Max"], ["center", "Ctr"], ["next-display", "Next"]];
            for (const [val, lbl] of layouts) {
              const tb = document.createElement("button");
              tb.className = "chip-btn";
              tb.style.minHeight = "40px";
              tb.textContent = lbl;
              tb.onclick = () => {
                sendDockAction({ action: "tile", name: app.name, bundleId: app.bundleId, layout: val });
                hideDockSheet();
              };
              tileGrid.appendChild(tb);
            }
            frag.appendChild(tileGrid);
          }

          const actRow = document.createElement("div");
          actRow.className = "dock-action-row";
          const mkAct = (lbl, fn, danger = false) => {
            const b = document.createElement("button");
            b.className = "chip-btn";
            b.style.minHeight = "42px";
            if (danger) { b.style.color = "var(--danger)"; b.style.borderColor = "rgba(239,68,68,0.4)"; }
            b.textContent = lbl;
            b.onclick = () => { fn(); hideDockSheet(); };
            return b;
          };
          actRow.appendChild(mkAct(app.running ? "Focus" : "Open", () => {
            sendDockAction({ action: "open", bundleId: app.bundleId, name: app.name });
            if (appPickerOpen && !appPickerStayOpen) closeAppLauncher();
          }));
          actRow.appendChild(mkAct("Pin/Unpin", () => sendDockAction({ action: "pin", bundleId: app.bundleId, name: app.name })));
          if (app.running) {
            actRow.appendChild(mkAct("Quit ⌘Q", () => sendDockAction({ action: "quit", bundleId: app.bundleId, name: app.name, pid: app.pid || 0 }), true));
          } else {
            actRow.appendChild(mkAct("Virtual Disp", () => {
              sendDockAction({ action: "open", bundleId: app.bundleId, name: app.name, targetDisplay: "virtual" });
              if (appPickerOpen && !appPickerStayOpen) closeAppLauncher();
            }));
          }
          frag.appendChild(actRow);

          const extraRow = document.createElement("div");
          extraRow.className = "dock-action-row";
          if (app.running) {
            extraRow.appendChild(mkAct("Hide ⌘H", () => sendDockAction({ action: "hide", bundleId: app.bundleId, name: app.name, pid: app.pid || 0 })));
            extraRow.appendChild(mkAct("Tile Left", () => sendDockAction({ action: "open", bundleId: app.bundleId, name: app.name, layout: "left" })));
            extraRow.appendChild(mkAct("Virtual Disp", () => sendDockAction({ action: "open", bundleId: app.bundleId, name: app.name, targetDisplay: "virtual" })));
          } else {
            extraRow.appendChild(mkAct("Tile Left", () => sendDockAction({ action: "open", bundleId: app.bundleId, name: app.name, layout: "left" })));
            extraRow.appendChild(mkAct("Tile Right", () => sendDockAction({ action: "open", bundleId: app.bundleId, name: app.name, layout: "right" })));
            extraRow.appendChild(mkAct("Finder", () => sendDockAction({ action: "reveal", bundleId: app.bundleId, name: app.name })));
          }
          frag.appendChild(extraRow);

          body.replaceChildren(frag);
          $("dock-sheet-backdrop").classList.remove("is-hidden");
        }

        async function fetchInstalledApps(force = false) {
          if (appPickerLoading) return;
          appPickerLoading = true;
          try {
            const url = force ? "/api/apps?refresh=1" : "/api/apps";
            const resp = await fetch(url, { credentials: "same-origin" });
            if (resp.ok) {
              const data = await resp.json();
              installedApps = Array.isArray(data.apps) ? data.apps : [];
            }
          } catch {}
          appPickerLoading = false;
          if (appPickerOpen) renderAppLauncher();
        }

        function openAppLauncher() {
          if (appPickerOpen) return;
          appPickerOpen = true;
          appPickerPrevTier = (tier === "video") ? "video" : lastVisualTier;
          if (tier === "video") {
            send({ type: "mode", tier: "paused" });
          }
          $("app-launcher-search").value = "";
          $("app-launcher-backdrop").classList.remove("is-hidden");
          history.pushState({ glideDrawer: "launcher" }, "");
          renderAppLauncher();
          fetchInstalledApps(false);
          send({ type: "shortcuts_list" });
        }

        function closeAppLauncher() {
          if (!appPickerOpen) return;
          appPickerOpen = false;
          $("app-launcher-backdrop").classList.add("is-hidden");
          if (appPickerPrevTier && tier === "video") {
            setTier(appPickerPrevTier, true);
          }
          appPickerPrevTier = null;
        }

        function renderAppLauncher() {
          const grid = $("app-launcher-grid");
          const q = ($("app-launcher-search").value || "").trim().toLowerCase();
          const frag = document.createDocumentFragment();

          if (appPickerFilter === "shortcuts") {
            const filtered = shortcutNames.filter((n) => !q || n.toLowerCase().includes(q));
            if (!filtered.length) {
              const p = document.createElement("div");
              p.className = "cc-sheet-empty";
              p.style.gridColumn = "1 / -1";
              p.textContent = shortcutNames.length ? "No matching Shortcuts." : "No Apple Shortcuts found on this Mac.";
              frag.appendChild(p);
            } else {
              for (const name of filtered) {
                const tile = document.createElement("button");
                tile.className = "app-tile";
                const iw = document.createElement("div");
                iw.className = "app-tile-icon-wrap";
                iw.style.background = "rgba(255,107,74,0.18)";
                iw.style.color = "var(--coral)";
                iw.style.fontSize = "24px";
                iw.style.fontWeight = "700";
                iw.textContent = "⌘";
                const lbl = document.createElement("span");
                lbl.className = "app-tile-label";
                lbl.textContent = name;
                const dot = document.createElement("span");
                dot.className = "app-tile-dot";
                tile.appendChild(iw); tile.appendChild(lbl); tile.appendChild(dot);
                tile.onclick = () => {
                  send({ type: "run_shortcut", name });
                  showToast(`Running ${name}`, "shortcut", 2000);
                  if (!appPickerStayOpen) closeAppLauncher();
                };
                frag.appendChild(tile);
              }
            }
            grid.replaceChildren(frag);
            return;
          }

          let list = installedApps.slice();
          if (appPickerFilter === "running") list = list.filter((a) => a.running);
          else if (appPickerFilter === "utilities") list = list.filter((a) => a.category === "utilities");
          if (q) list = list.filter((a) => (a.name || "").toLowerCase().includes(q) || (a.bundleId || "").toLowerCase().includes(q));

          const runCount = installedApps.filter((a) => a.running).length;
          const runBtn = document.querySelector('.launcher-filter-btn[data-lfilter="running"]');
          if (runBtn) runBtn.textContent = `Running (${runCount})`;

          if (!list.length) {
            const p = document.createElement("div");
            p.className = "cc-sheet-empty";
            p.style.gridColumn = "1 / -1";
            p.textContent = appPickerLoading ? "Indexing Mac applications…" : "No matching applications.";
            frag.appendChild(p);
          } else {
            for (const app of list) {
              const tile = document.createElement("button");
              tile.className = "app-tile" + (app.active ? " active" : app.running ? " running" : "");
              const iw = document.createElement("div");
              iw.className = "app-tile-icon-wrap";
              const img = document.createElement("img");
              img.alt = "";
              img.loading = "lazy";
              img.decoding = "async";
              img.src = appIconURL(app);
              img.onerror = () => {
                iw.textContent = (app.name || "?").slice(0, 1).toUpperCase();
                iw.classList.add("app-tile-fallback");
              };
              iw.appendChild(img);
              if (app.isAccessory) {
                const badge = document.createElement("span");
                badge.className = "app-tile-badge";
                badge.textContent = "Bar";
                iw.appendChild(badge);
              }
              const lbl = document.createElement("span");
              lbl.className = "app-tile-label";
              lbl.textContent = app.name;
              const dot = document.createElement("span");
              dot.className = "app-tile-dot";
              tile.appendChild(iw); tile.appendChild(lbl); tile.appendChild(dot);
              attachLongPress(
                tile,
                () => {
                  sendDockAction({ action: "open", bundleId: app.bundleId, name: app.name, targetDisplay: "active" });
                  if (!appPickerStayOpen) {
                    closeAppLauncher();
                    if (tier === "control" || tier === "stats") setTier(lastVisualTier || "video", true);
                  }
                },
                () => openDockAppSheet(app)
              );
              frag.appendChild(tile);
            }
          }
          grid.replaceChildren(frag);
        }

        $("app-launcher-close").onclick = () => closeAppLauncher();
        $("app-launcher-search").addEventListener("input", () => renderAppLauncher());
        $("app-launcher-refresh").onclick = () => { fetchInstalledApps(true); send({ type: "shortcuts_list" }); showToast("Refreshing app index…", "", 1600); };
        $("app-launcher-stay").onclick = () => {
          appPickerStayOpen = !appPickerStayOpen;
          $("app-launcher-stay").textContent = appPickerStayOpen ? "Stay Open: On" : "Stay Open: Off";
          $("app-launcher-stay").classList.toggle("accent", appPickerStayOpen);
        };
        document.querySelectorAll(".launcher-filter-btn").forEach((b) => {
          b.onclick = () => {
            appPickerFilter = b.dataset.lfilter || "all";
            document.querySelectorAll(".launcher-filter-btn").forEach((x) => x.classList.toggle("active", x.dataset.lfilter === appPickerFilter));
            renderAppLauncher();
          };
        });
        syncBottomChrome();

        function updatePower(p) {
          if (!p) return;
          keepAwake = !!p.keepAwakeActive;
          $("awake-btn").classList.toggle("awake", keepAwake);
          if (typeof p.virtualDisplayActive === "boolean") {
            virtualDisplayActive = p.virtualDisplayActive;
            if (!virtualDisplayActive) virtualDisplayPreset = null;
            syncVDispBtn();
          }
          if (typeof Deck !== "undefined") Deck.syncToggles();
          if ($("cc-awake-btn")) {
            if ($("cc-awake-lbl")) $("cc-awake-lbl").textContent = keepAwake ? "Awake: On" : "Awake: Off";
            $("cc-awake-btn").classList.toggle("on", keepAwake);
          }
          if ($("cc-vdisp-btn")) {
            $("cc-vdisp-btn").textContent = virtualDisplayActive ? `🖥 VDisp: ${VDISP_NAMES[virtualDisplayPreset] || "On"}` : "🖥 VDisp: Off";
            $("cc-vdisp-btn").classList.toggle("on", virtualDisplayActive);
          }
          const banner = $("banner");
          if (p.state === "awake") {
            banner.classList.add("hidden");
            return;
          }
          banner.classList.remove("hidden");
          banner.classList.toggle("locked", p.state === "locked");
          $("banner-msg").textContent = p.message || p.state;
          $("wake-btn").classList.toggle("hidden", p.state !== "displayAsleep" && p.state !== "locked");
          if (p.state === "locked" && /^vnc:\/\//i.test(vncURL || "")) {
            $("vnc-btn").href = vncURL;
            $("vnc-btn").classList.remove("hidden");
          } else {
            $("vnc-btn").classList.add("hidden");
          }
          $("banner-hints").textContent = (p.caveatHints || []).slice(0, 2).join(" ");
        }

        function createVideoDecoder() {
          return new VideoDecoder({
            output: (frame) => {
              if (canvas.width !== frame.displayWidth || canvas.height !== frame.displayHeight) {
                canvas.width = frame.displayWidth; canvas.height = frame.displayHeight; fitCanvas();
              }
              ctx.drawImage(frame, 0, 0);
              frame.close();
              if (!hasFrame) { hasFrame = true; $("empty-canvas").classList.add("hidden"); }
            },
            error: () => { requestVideoRecovery("decoder_err"); }
          });
        }

        function requestVideoRecovery(reason) {
          videoReady = false;
          awaitingKeyFrame = true;
          const now = Date.now();
          if (now - lastKeyReqMs < 1000) return;
          lastKeyReqMs = now;
          if (typeof VideoDecoder !== "undefined" && lastVideoConfig && tier === "video") {
            try {
              if (videoDecoder) {
                try { videoDecoder.close(); } catch {}
              }
              videoDecoder = createVideoDecoder();
              videoDecoder.configure(lastVideoConfig);
              videoReady = true;
            } catch {
              videoDecoder = null;
              videoReady = false;
              showToast("Video codec error — retrying", "error");
            }
          }
          send({ type: "keyframe" });
        }

        function fmtUptime(sec) {
          const s = Math.max(0, Math.floor(sec || 0));
          const d = Math.floor(s / 86400);
          const h = Math.floor((s % 86400) / 3600);
          const m = Math.floor((s % 3600) / 60);
          return d > 0 ? `${d}d ${h}h ${m}m` : (h > 0 ? `${h}h ${m}m` : `${m}m`);
        }
        function fmtGB(bytes) {
          return ((bytes || 0) / 1073741824).toFixed(1);
        }
        function fmtRateKB(bps) {
          const v = Math.max(0, Number(bps || 0));
          if (v >= 1048576) return `${(v / 1048576).toFixed(1)}M/s`;
          return `${(v / 1024).toFixed(v >= 102400 ? 0 : 1)}K/s`;
        }
        function pushHist(arr, val) {
          arr.push(Number.isFinite(val) ? val : 0);
          if (arr.length > STAT_HIST_MAX) arr.shift();
        }
        function drawSparkline(el, series, fixedMax = 0, minMax = 1) {
          if (!el) return;
          const rect = el.getBoundingClientRect();
          const w = Math.max(120, Math.round(rect.width || 280));
          const h = Math.max(40, Math.round(rect.height || 58));
          const dpr = Math.min(window.devicePixelRatio || 1, 3);
          if (el.width !== Math.round(w * dpr) || el.height !== Math.round(h * dpr)) {
            el.width = Math.round(w * dpr);
            el.height = Math.round(h * dpr);
          }
          const c = el.getContext("2d");
          c.setTransform(dpr, 0, 0, dpr, 0, 0);
          c.clearRect(0, 0, w, h);
          let maxV = fixedMax > 0 ? fixedMax : Math.max(1, minMax);
          if (fixedMax <= 0) {
            for (const s of series) {
              for (const v of s.data) if (v > maxV) maxV = v;
            }
          }
          c.strokeStyle = "rgba(247,245,239,0.08)";
          c.lineWidth = 1;
          c.beginPath();
          c.moveTo(0, Math.round(h * 0.5) + 0.5);
          c.lineTo(w, Math.round(h * 0.5) + 0.5);
          c.stroke();
          for (const s of series) {
            const arr = s.data;
            if (!arr.length) continue;
            const step = arr.length > 1 ? w / (STAT_HIST_MAX - 1) : 0;
            const xOff = w - (arr.length - 1) * step;
            c.beginPath();
            for (let i = 0; i < arr.length; i++) {
              const x = xOff + i * step;
              const y = h - 2 - Math.max(0, Math.min(1, arr[i] / maxV)) * (h - 6);
              if (i === 0) c.moveTo(x, y); else c.lineTo(x, y);
            }
            if (s.fill) {
              c.save();
              c.lineTo(w, h);
              c.lineTo(xOff, h);
              c.closePath();
              c.fillStyle = s.fill;
              c.fill();
              c.restore();
            }
            c.strokeStyle = s.stroke;
            c.lineWidth = 1.6;
            c.stroke();
          }
        }
        function setHealthCell(id, text, cls = "") {
          const el = $(id);
          if (!el) return;
          el.textContent = text;
          el.className = cls ? `st-kv-v ${cls}` : "st-kv-v";
        }
        function renderSysStats(m) {
          if (!m) return;
          $("st-host").textContent = m.hostname || "Mac";
          $("st-os").textContent = m.osVersion || "macOS";
          $("st-uptime").textContent = `Up ${fmtUptime(m.uptimeSec)}`;
          const ld = Array.isArray(m.load) ? m.load : [];
          $("st-load").textContent = ld.length >= 3
            ? `Load ${ld[0].toFixed(2)} / ${ld[1].toFixed(2)} / ${ld[2].toFixed(2)}`
            : "Load —";
          const th = String(m.thermal || "nominal");
          const thEl = $("st-thermal");
          thEl.textContent = th;
          thEl.className = "st-pill " + (th === "nominal" ? "mint" : (th === "fair" ? "amber" : "danger"));
          const bat = m.battery || {};
          $("st-battery").textContent = bat.present
            ? `Bat ${bat.percent !== null && bat.percent !== undefined ? bat.percent + "%" : "—"}${bat.charging ? " ⚡" : ""}`
            : "AC / —";

          const cpu = m.cpu || {};
          const cpuTot = Number(cpu.total || 0);
          $("st-cpu-total").textContent = `${cpuTot.toFixed(1)}%`;
          $("st-cpu-sub").textContent = `User ${Number(cpu.user || 0).toFixed(1)}% · Sys ${Number(cpu.sys || 0).toFixed(1)}%`;
          drawSparkline($("st-cpu-spark"), [
            { data: cpuTotalHist, stroke: "#ff6b4a", fill: "rgba(255,107,74,0.18)" },
            { data: cpuSysHist, stroke: "#fbbf24" },
          ], 100);
          const cores = Array.isArray(cpu.cores) ? cpu.cores : [];
          const coresEl = $("st-cores");
          if (coresEl.children.length !== cores.length) {
            const frag = document.createDocumentFragment();
            for (let i = 0; i < cores.length; i++) {
              const bar = document.createElement("div");
              bar.className = "st-core-bar";
              frag.appendChild(bar);
            }
            coresEl.replaceChildren(frag);
          }
          for (let i = 0; i < cores.length; i++) {
            const p = Math.max(0, Math.min(100, Number(cores[i] || 0)));
            const bar = coresEl.children[i];
            bar.style.height = `${Math.max(2, Math.round((p / 100) * 22))}px`;
            bar.style.backgroundColor = p >= 80 ? "#ff6b4a" : (p >= 50 ? "#fbbf24" : "#34d399");
          }

          const mem = m.mem || {};
          const memTot = Math.max(1, Number(mem.total || 0));
          $("st-mem-val").textContent = `${fmtGB(mem.used)} / ${fmtGB(mem.total)} GB`;
          $("st-mem-wired").style.width = `${Math.min(100, (Number(mem.wired || 0) / memTot) * 100).toFixed(1)}%`;
          $("st-mem-active").style.width = `${Math.min(100, (Number(mem.active || 0) / memTot) * 100).toFixed(1)}%`;
          $("st-mem-comp").style.width = `${Math.min(100, (Number(mem.compressed || 0) / memTot) * 100).toFixed(1)}%`;
          $("st-leg-wired").textContent = `W ${fmtGB(mem.wired)}`;
          $("st-leg-active").textContent = `A ${fmtGB(mem.active)}`;
          $("st-leg-comp").textContent = `C ${fmtGB(mem.compressed)}`;
          $("st-leg-free").textContent = `F ${fmtGB(mem.free)}`;
          $("st-swap").textContent = Number(mem.swapTotal || 0) > 0
            ? `Swap ${fmtGB(mem.swapUsed)}/${fmtGB(mem.swapTotal)}G`
            : "Swap 0";

          const net = m.net || {};
          $("st-net-en").textContent = `↓ ${fmtRateKB(net.rxBps)} · ↑ ${fmtRateKB(net.txBps)}`;
          $("st-net-ts").textContent = `TS ↓ ${fmtRateKB(net.tsRxBps)} · ↑ ${fmtRateKB(net.tsTxBps)}`;
          drawSparkline($("st-net-spark"), [
            { data: netRxHist, stroke: "#34d399", fill: "rgba(52,211,153,0.14)" },
            { data: netTxHist, stroke: "#ff6b4a" },
          ], 0, 1024);

          const disk = m.disk || {};
          const dTot = Math.max(1, Number(disk.total || 0));
          const dUsed = Math.max(0, Number(disk.total || 0) - Number(disk.free || 0));
          const dPct = Math.min(100, (dUsed / dTot) * 100);
          $("st-disk-val").textContent = `${fmtGB(dUsed)} / ${fmtGB(disk.total)} GB · ${dPct.toFixed(0)}%`;
          const dFill = $("st-disk-fill");
          dFill.style.width = `${dPct.toFixed(1)}%`;
          dFill.style.backgroundColor = dPct >= 92 ? "#ef4444" : (dPct >= 80 ? "#fbbf24" : "#34d399");

          const g = m.glide || {};
          $("st-g-tier").textContent = `tab ${g.tier === "video" || !g.tier ? "feed" : g.tier}`;
          setHealthCell("st-g-clients", String(g.clients ?? 0));
          setHealthCell("st-g-feed", g.feedPaused ? "Paused" : "Live", g.feedPaused ? "warn" : "ok");
          setHealthCell("st-g-abr", g.abrKbps > 0 ? `${g.abrKbps}k` : "—");
          setHealthCell("st-g-stt", g.sttModel ? String(g.sttModel) : "—");
          setHealthCell("st-g-awake", g.keepAwake ? "On" : "Off", g.keepAwake ? "ok" : "");
          setHealthCell("st-g-vdisp", g.virtualDisplayActive ? "On" : "Off", g.virtualDisplayActive ? "ok" : "");
          setHealthCell("st-g-ax", g.axGranted ? "OK" : "No", g.axGranted ? "ok" : "err");
          setHealthCell("st-g-scr", g.scrGranted ? "OK" : "No", g.scrGranted ? "ok" : "err");

          const procs = Array.isArray(m.procs) ? m.procs.slice(0, 8) : [];
          const frag = document.createDocumentFragment();
          for (const p of procs) {
            const row = document.createElement("div");
            row.className = "st-proc-row";
            const pidEl = document.createElement("span");
            pidEl.className = "st-mono";
            pidEl.textContent = String(p.pid ?? "");
            const nameEl = document.createElement("span");
            nameEl.className = "st-proc-name";
            nameEl.textContent = String(p.name || "");
            const cpuEl = document.createElement("span");
            cpuEl.className = "st-num";
            cpuEl.textContent = `${Number(p.cpu || 0).toFixed(1)}%`;
            const memEl = document.createElement("span");
            memEl.className = "st-num st-mono";
            memEl.textContent = `${Math.round(Number(p.memBytes || 0) / 1048576)}M`;
            row.appendChild(pidEl);
            row.appendChild(nameEl);
            row.appendChild(cpuEl);
            row.appendChild(memEl);
            frag.appendChild(row);
          }
          $("st-procs").replaceChildren(frag);
        }

        async function handleBinary(buf) {
          // 0x11 Mac audio out is decoupled from video tiers (plays across Control, Stats, and Paused).
          if (buf.byteLength > 0 && new Uint8Array(buf)[0] === 0x11) {
            handleMacAudioPacket(buf);
            return;
          }
          if (tier === "paused" || tier === "stats" || tier === "control" || tier === "deck") return;
          bytesWindow += buf.byteLength;
          const view = new DataView(buf);
          const u8 = new Uint8Array(buf);
          const type = u8[0];

          if (type === 0x03) {
            if (u8.length < 7) return;
            const w = view.getUint16(2), h = view.getUint16(4);
            const strLen = u8[6];
            if (7 + strLen > u8.length) return;
            const codec = new TextDecoder().decode(u8.subarray(7, 7 + strLen));
            const desc = u8.slice(7 + strLen);
            if (typeof VideoDecoder === "undefined") {
              showToast("WebCodecs unavailable", "error");
              return;
            }
            try {
              if (videoDecoder) videoDecoder.close();
              lastVideoConfig = { codec, codedWidth: w, codedHeight: h, description: desc, hardwareAcceleration: "prefer-hardware", optimizeForLatency: true };
              videoDecoder = createVideoDecoder();
              videoDecoder.configure(lastVideoConfig);
              awaitingKeyFrame = true;
              videoReady = true;
            } catch {
              videoDecoder = null;
              videoReady = false;
              lastVideoConfig = null;
              awaitingKeyFrame = true;
              showToast("Video codec unsupported", "error");
            }
          } else if (type === 0x04 && tier === "video") {
            if (u8.length < 6) return;
            const isKey = (u8[1] & 1) !== 0;
            if (!isKey && awaitingKeyFrame) return;
            if (!videoReady || !videoDecoder || videoDecoder.state !== "configured") {
              requestVideoRecovery("not_configured");
              return;
            }
            const tsUs = view.getUint32(2) * 1000;
            try {
              videoDecoder.decode(new EncodedVideoChunk({ type: isKey ? "key" : "delta", timestamp: tsUs, data: u8.slice(6) }));
              if (isKey) awaitingKeyFrame = false;
            } catch {
              requestVideoRecovery("decode_err");
            }
          }
        }

        // Touch & pointer gestures on canvas
        function normCoords(clientX, clientY) {
          const r = canvas.getBoundingClientRect();
          if (r.width <= 0 || r.height <= 0) return null;
          return { nx: Math.max(0, Math.min(1, (clientX - r.left) / r.width)), ny: Math.max(0, Math.min(1, (clientY - r.top) / r.height)) };
        }

        let tStart = null, lastTapTime = 0, longTimer = null, pinchStart = null, scrollAccumY = 0, scrollAccumX = 0, lastScrollSent = 0;
        const wrap = $("canvas-wrap");
        wrap.addEventListener("contextmenu", (e) => e.preventDefault());
        wrap.addEventListener("touchstart", (e) => {
          if (e.target.classList.contains("hint-pill")) return;
          if (e.touches.length === 2) {
            clearTimeout(longTimer); tStart = null;
            const [a, b] = e.touches;
            pinchStart = { dist: Math.hypot(a.clientX - b.clientX, a.clientY - b.clientY), scale, panX, panY, mx: (a.clientX + b.clientX) / 2, my: (a.clientY + b.clientY) / 2 };
            return;
          }
          if (e.touches.length === 1) {
            const t = e.touches[0];
            tStart = { x: t.clientX, y: t.clientY, lx: t.clientX, ly: t.clientY, moved: false, firedLong: false };
            dragOriginNorm = normCoords(t.clientX, t.clientY);
            scrollAccumX = 0; scrollAccumY = 0;
            longTimer = setTimeout(() => {
              if (tStart && !tStart.moved) {
                tStart.firedLong = true;
                const p = normCoords(tStart.x, tStart.y);
                if (p) { spawnRipple(tStart.x, tStart.y); send({ type: "tap", ...p, clicks: 1, button: "right" }); }
              }
            }, 460);
          }
        }, { passive: true });

        wrap.addEventListener("touchmove", (e) => {
          if (e.touches.length === 2 && pinchStart) {
            const [a, b] = e.touches;
            const d = Math.hypot(a.clientX - b.clientX, a.clientY - b.clientY);
            scale = Math.max(1, Math.min(4, pinchStart.scale * (d / Math.max(10, pinchStart.dist))));
            const mx = (a.clientX + b.clientX) / 2, my = (a.clientY + b.clientY) / 2;
            panX = pinchStart.panX + (mx - pinchStart.mx);
            panY = pinchStart.panY + (my - pinchStart.my);
            if (scale <= 1.01) { scale = 1; panX = 0; panY = 0; }
            applyTransform();
            return;
          }
          if (e.touches.length === 1 && tStart) {
            const t = e.touches[0];
            const dx = t.clientX - tStart.lx, dy = t.clientY - tStart.ly;
            tStart.lx = t.clientX; tStart.ly = t.clientY;
            if (Math.hypot(t.clientX - tStart.x, t.clientY - tStart.y) > 8) {
              tStart.moved = true; clearTimeout(longTimer);
            }
            if (!tStart.moved) return;
            if (inputMode === "trackpad") {
              const now = performance.now();
              if (now - lastMoveSent > 16) {
                send({ type: "move_delta", dx: dx * 1.6, dy: dy * 1.6 });
                lastMoveSent = now;
              }
            } else if (inputMode === "drag") {
              // Final drag dispatched on touchend from dragOriginNorm -> endNorm
            } else if (scale > 1.02) {
              panX += dx; panY += dy; applyTransform();
            } else {
              scrollAccumX += dx; scrollAccumY += dy;
              const now = performance.now();
              if (now - lastScrollSent > 70 && (Math.abs(scrollAccumY) > 12 || Math.abs(scrollAccumX) > 12)) {
                const p = normCoords(t.clientX, t.clientY);
                if (p) send({ type: "scroll", ...p, dx: Math.round(-scrollAccumX / 24), dy: Math.round(-scrollAccumY / 24) });
                scrollAccumX = 0; scrollAccumY = 0; lastScrollSent = now;
              }
            }
          }
        }, { passive: true });

        wrap.addEventListener("touchend", (e) => {
          clearTimeout(longTimer);
          if (e.touches.length < 2) pinchStart = null;
          if (tStart && tStart.moved && inputMode === "drag" && dragOriginNorm && e.changedTouches.length) {
            const t = e.changedTouches[0];
            const endP = normCoords(t.clientX, t.clientY);
            if (endP) {
              send({ type: "drag", nx1: dragOriginNorm.nx, ny1: dragOriginNorm.ny, nx2: endP.nx, ny2: endP.ny });
              inputMode = "touch"; syncInputModeBtns();
            }
          } else if (tStart && !tStart.moved && !tStart.firedLong && e.changedTouches.length) {
            const t = e.changedTouches[0];
            const p = normCoords(t.clientX, t.clientY);
            if (p) {
              const now = performance.now();
              const clicks = (now - lastTapTime < 280) ? 2 : 1;
              lastTapTime = now;
              spawnRipple(t.clientX, t.clientY);
              send({ type: "tap", ...p, clicks, button: "left" });
            }
          }
          if (e.touches.length === 0) { tStart = null; dragOriginNorm = null; }
        });

        // Desktop pointer/wheel fallback for testing
        canvas.addEventListener("click", (e) => {
          if (e.pointerType === "touch") return;
          const p = normCoords(e.clientX, e.clientY);
          if (p) { spawnRipple(e.clientX, e.clientY); send({ type: "tap", ...p, clicks: 1, button: "left" }); }
        });
        wrap.addEventListener("wheel", (e) => {
          e.preventDefault();
          const p = normCoords(e.clientX, e.clientY);
          if (p) send({ type: "scroll", ...p, dx: Math.round(e.deltaX / 30), dy: Math.round(e.deltaY / 30) });
        }, { passive: false });

        // Unlimited Continuous Dictation: 16 kHz mono Int16 PCM via pre-warmed AudioWorkletNode
        // with 0x12 BE sequence framing, 30 s un-ACKed reconnect retry ring, Tap-to-Lock, and live strip.
        const IDLE_MIC_RELEASE_MS = 10000;
        const WARM_IDLE_MIC_RELEASE_MS = 30000;
        const PRE_ROLL_SAMPLES = 2880; // 180 ms @ 16 kHz mono Int16 (5760 bytes)
        const DICTATE_RING_MAX_CHUNKS = 750; // ~30 s @ 40 ms/chunk (~960 KB max RAM)
        const TAP_LOCK_MS = 280;
        let audioCtx = null, micStream = null, micSource = null, micNode = null, micMute = null, micWorkletURL = null;
        let workletLoaded = false, pttActive = false, pttSentStart = false, idleMicTimer = null, micReadyPromise = null;
        let uttSeq = 0, pendingEndSeq = 0, pendingEndTimer = null;
        let dictateSessionId = null, dictateSeq = 0, dictateLastAckedSeq = -1, dictateDropCount = 0;
        let dictateUnackedRing = []; // [{ seq, pkt }]
        let dictateLocked = false, dictateStartedAt = 0, dictateElapsedSec = 0, dictateTimerHandle = null;
        let dictateCommittedSegments = []; // [{ segId, text }]
        let dictateCommittedIdSet = new Set();
        let dictatePartialText = "", dictateSyncState = "idle", dictateLastCommitAt = 0;
        let dictateStripCollapsed = false;
        let pttPointerDownAt = 0, pttPendingUnlockTap = false;
        const audioConstraints = { channelCount: 1, echoCancellation: false, noiseSuppression: true, autoGainControl: true };
        const preRollBuf = new Int16Array(PRE_ROLL_SAMPLES);
        let preRollWrite = 0, preRollFilled = 0;

        function newDictateSessionId() {
          if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
            return crypto.randomUUID();
          }
          return "d-" + Date.now().toString(36) + "-" + Math.random().toString(36).slice(2, 10);
        }
        function fmtElapsed(sec) {
          const s = Math.max(0, Math.floor(sec || 0));
          const h = Math.floor(s / 3600);
          const m = Math.floor((s % 3600) / 60);
          const r = s % 60;
          const mm = String(m).padStart(2, "0");
          const rr = String(r).padStart(2, "0");
          return h > 0 ? `${h}:${mm}:${rr}` : `${mm}:${rr}`;
        }
        function encodeSeqPCM16(seq, buf) {
          const u8 = new Uint8Array(buf);
          const pkt = new Uint8Array(5 + u8.byteLength);
          const dv = new DataView(pkt.buffer, pkt.byteOffset, pkt.byteLength);
          pkt[0] = 0x12;
          dv.setUint32(1, seq >>> 0, false); // big-endian UInt32
          pkt.set(u8, 5);
          return pkt;
        }
        function applyDictateAck(sessionId, rawAck) {
          if (dictateSessionId && sessionId && sessionId !== dictateSessionId) return;
          const ack = Number(rawAck);
          if (!Number.isFinite(ack) || ack < 0) return;
          if (ack > dictateLastAckedSeq) {
            dictateLastAckedSeq = ack;
          }
          if (dictateUnackedRing.length > 0) {
            let drop = 0;
            while (drop < dictateUnackedRing.length && dictateUnackedRing[drop].seq <= dictateLastAckedSeq) drop++;
            if (drop > 0) dictateUnackedRing.splice(0, drop);
          }
          if (pttActive && dictateSyncState !== "reconnecting") {
            dictateSyncState = dictateUnackedRing.length > 0 ? "syncing" : "synced";
            updateDictateSyncUI();
          }
        }
        function updateDictateSyncUI() {
          const dot = $("dictate-dot");
          const syncEl = $("dictate-sync");
          const statusEl = $("dictate-status");
          if (!dot || !syncEl || !statusEl) return;
          if (pttActive) {
            if (dictateSyncState === "reconnecting") {
              dot.className = "dictate-dot reconn";
              statusEl.textContent = dictateLocked ? "Hands-free" : "Listening";
              syncEl.textContent = "Reconnecting…";
              syncEl.className = "dictate-sync warn";
            } else if (dictateSyncState === "syncing") {
              dot.className = "dictate-dot live";
              statusEl.textContent = dictateLocked ? "Hands-free" : "Listening";
              syncEl.textContent = "Syncing…";
              syncEl.className = "dictate-sync warn";
            } else {
              dot.className = "dictate-dot live";
              statusEl.textContent = dictateLocked ? "Hands-free" : "Listening";
              syncEl.textContent = dictateLastAckedSeq >= 0 ? "Synced" : "";
              syncEl.className = dictateLastAckedSeq >= 0 ? "dictate-sync synced" : "dictate-sync";
            }
          } else {
            dot.className = "dictate-dot done";
            statusEl.textContent = dictateCommittedSegments.length ? "Dictated" : "Ready";
            syncEl.textContent = "";
            syncEl.className = "dictate-sync";
          }
        }
        function renderDictateStrip() {
          const strip = $("dictate-strip");
          if (!strip) return;
          const hasContent = dictateCommittedSegments.length > 0 || !!dictatePartialText;
          const shouldShow = pttActive || hasContent;
          const wasHidden = strip.classList.contains("hidden");
          strip.classList.toggle("hidden", !shouldShow);
          strip.classList.toggle("collapsed", pttActive && dictateStripCollapsed);
          const stopBtn = $("dictate-stop-btn");
          if (stopBtn) stopBtn.classList.toggle("hidden", !(pttActive && dictateLocked));
          const dismissBtn = $("dictate-dismiss-btn");
          if (dismissBtn) {
            if (pttActive) {
              dismissBtn.textContent = dictateStripCollapsed ? "▾" : "–";
              dismissBtn.setAttribute("aria-label", dictateStripCollapsed ? "Expand dictation transcript" : "Collapse dictation transcript");
            } else {
              dismissBtn.textContent = "×";
              dismissBtn.setAttribute("aria-label", "Dismiss dictation transcript");
            }
          }
          const timerEl = $("dictate-timer");
          if (timerEl) timerEl.textContent = fmtElapsed(dictateElapsedSec);
          const committedEl = $("dictate-committed");
          const partialEl = $("dictate-partial");
          if (committedEl) committedEl.textContent = dictateCommittedSegments.map((s) => s.text).join(" ");
          if (partialEl) partialEl.textContent = dictatePartialText || "";
          updateDictateSyncUI();
          const body = $("dictate-body");
          if (body && shouldShow && !strip.classList.contains("collapsed")) {
            body.scrollTop = body.scrollHeight;
          }
          if (wasHidden !== strip.classList.contains("hidden")) {
            syncBottomChrome();
            fitCanvas();
          }
        }
        function syncPTTButtonUI() {
          const btn = $("ptt-btn");
          if (!btn) return;
          const stopBtn = $("stop-btn");
          if (pttActive) {
            btn.classList.add("rec");
            btn.classList.toggle("locked", dictateLocked);
            btn.setAttribute("aria-pressed", "true");
            const elapsed = fmtElapsed(dictateElapsedSec);
            if (dictateLocked) {
              btn.textContent = `Stop · ${elapsed}`;
              btn.setAttribute("aria-label", `Stop hands-free dictation, ${elapsed}`);
            } else {
              btn.textContent = `Live · ${elapsed}`;
              btn.setAttribute("aria-label", `Recording dictation, ${elapsed}`);
            }
            if (stopBtn) {
              stopBtn.setAttribute("aria-label", "Cancel dictation");
              stopBtn.title = "Cancel dictation";
            }
          } else {
            btn.classList.remove("rec", "locked");
            btn.setAttribute("aria-pressed", "false");
            btn.textContent = "Hold";
            btn.setAttribute("aria-label", "Hold to dictate, or tap to lock hands-free");
            if (stopBtn) {
              stopBtn.setAttribute("aria-label", "Stop");
              stopBtn.title = "Stop";
            }
          }
        }
        function startDictateTimer() {
          stopDictateTimer();
          dictateStartedAt = Date.now();
          dictateElapsedSec = 0;
          dictateTimerHandle = setInterval(() => {
            if (!pttActive) { stopDictateTimer(); return; }
            const next = Math.floor((Date.now() - dictateStartedAt) / 1000);
            if (next !== dictateElapsedSec) {
              dictateElapsedSec = next;
              const timerEl = $("dictate-timer");
              if (timerEl) timerEl.textContent = fmtElapsed(dictateElapsedSec);
              syncPTTButtonUI();
            }
          }, 250);
        }
        function stopDictateTimer() {
          if (dictateTimerHandle) { clearInterval(dictateTimerHandle); dictateTimerHandle = null; }
        }
        function setDictateLocked(locked) {
          dictateLocked = !!locked;
          syncPTTButtonUI();
          renderDictateStrip();
        }
        function dismissDictateStrip() {
          if (pttActive) {
            dictateStripCollapsed = !dictateStripCollapsed;
            renderDictateStrip();
            syncBottomChrome();
            fitCanvas();
            return;
          }
          dictateCommittedSegments = [];
          dictateCommittedIdSet.clear();
          dictatePartialText = "";
          dictateElapsedSec = 0;
          dictateStripCollapsed = false;
          renderDictateStrip();
        }

        function readTrackSettings(stream) {
          if (!stream) return null;
          const track = stream.getAudioTracks ? stream.getAudioTracks()[0] : (stream.getTracks ? stream.getTracks()[0] : null);
          if (!track || typeof track.getSettings !== "function") return null;
          const s = track.getSettings() || {};
          return {
            echoCancellation: s.echoCancellation,
            noiseSuppression: s.noiseSuppression,
            autoGainControl: s.autoGainControl,
            sampleRate: s.sampleRate,
            channelCount: s.channelCount,
          };
        }
        function createVoiceStats() {
          return {
            inputSampleRate: 0,
            trackSettings: null,
            pttDownAt: 0,
            firstPcmAt: 0,
            pttColdStartMs: 0,
            pttUpAt: 0,
            audioEndAt: 0,
            endToTranscriptMs: 0,
            preRollSamplesFlushed: 0,
            chunksSent: 0,
            bytesSent: 0,
            zeroChunks: 0,
            totalSamples: 0,
            peakAbs: 0,
            sumSq: 0,
            clippedSamples: 0,
            lastChunkAt: 0,
            sumChunkGapMs: 0,
            gapCount: 0,
            maxChunkGapMs: 0,
            partialsSeen: 0,
            firstPartialMs: null,
            lastPartialText: "",
            lastTranscript: "",
            lastSttMs: 0,
            lastResultSummary: "",
            lastResultTier: "",
            lastResultTotalMs: 0,
            lastResultAt: 0,
          };
        }
        let voiceStats = createVoiceStats();
        function resetVoiceStats() {
          voiceStats = createVoiceStats();
          voiceStats.inputSampleRate = audioCtx ? audioCtx.sampleRate : 0;
          voiceStats.trackSettings = readTrackSettings(micStream);
        }
        Object.defineProperty(window, "__glideVoiceStats", {
          configurable: true,
          get: () => {
            const peakDbfs = voiceStats.peakAbs > 0 ? 20 * Math.log10(voiceStats.peakAbs / 32768) : -120;
            const rms = voiceStats.totalSamples > 0 ? Math.sqrt(voiceStats.sumSq / voiceStats.totalSamples) : 0;
            const rmsDbfs = rms > 0 ? 20 * Math.log10(rms / 32768) : -120;
            const zeroChunkRatio = voiceStats.chunksSent > 0 ? voiceStats.zeroChunks / voiceStats.chunksSent : 0;
            const avgChunkGapMs = voiceStats.gapCount > 0 ? voiceStats.sumChunkGapMs / voiceStats.gapCount : 0;
            return {
              ...voiceStats,
              sampleRate: voiceStats.inputSampleRate,
              coldStartMs: voiceStats.pttColdStartMs,
              trackSettings: voiceStats.trackSettings ? { ...voiceStats.trackSettings } : null,
              peakDbfs,
              rmsDbfs,
              zeroChunkRatio,
              avgChunkGapMs,
            };
          },
        });
        window.__glideResetVoiceStats = resetVoiceStats;
        window.__glideSetAudioConstraints = (overrides) => {
          if (overrides && typeof overrides === "object") {
            for (const k of ["echoCancellation", "noiseSuppression", "autoGainControl"]) {
              if (typeof overrides[k] === "boolean") audioConstraints[k] = overrides[k];
            }
          }
          if (!pttActive) releaseMicStream();
          return { ...audioConstraints };
        };

        const WORKLET_SRC = `
          const TARGET_CHUNK_SAMPLES = 640; // 40 ms @ 16 kHz mono Int16
          class GlidePCMProcessor extends AudioWorkletProcessor {
            constructor() {
              super();
              this.outRate = 16000;
              this.inRate = sampleRate;
              this.phase = 0;
              this.acc = 0;
              this.wSum = 0;
              this.prevX = 0;
              this.hasPrev = false;
              this.outBuf = new Int16Array(TARGET_CHUNK_SAMPLES);
              this.outLen = 0;
              this.port.onmessage = (ev) => {
                const msg = ev && ev.data;
                if (msg && msg.type === "flush") {
                  this.flushOut(msg.seq);
                }
              };
            }
            flushOut(seq) {
              if (this.outLen > 0) {
                const tail = this.outBuf.slice(0, this.outLen);
                this.outLen = 0;
                this.port.postMessage(tail.buffer, [tail.buffer]);
              }
              if (seq !== undefined) {
                this.port.postMessage({ type: "flushed", seq });
              }
            }
            process(inputs) {
              const ch = inputs[0] && inputs[0][0];
              if (!ch || !ch.length) return true;
              const inRate = sampleRate;
              if (inRate !== this.inRate) {
                this.inRate = inRate;
                this.phase = 0;
                this.acc = 0;
                this.wSum = 0;
                this.prevX = 0;
                this.hasPrev = false;
              }
              const outRate = this.outRate;
              const doPreFilter = inRate > outRate;
              for (let i = 0; i < ch.length; i++) {
                const raw = ch[i];
                let x = raw;
                if (doPreFilter) {
                  x = this.hasPrev ? 0.5 * (raw + this.prevX) : raw;
                  this.prevX = raw;
                  this.hasPrev = true;
                }
                let rem = outRate;
                while (rem > 0) {
                  const need = inRate - this.phase;
                  if (rem < need) {
                    this.acc += x * rem;
                    this.wSum += rem;
                    this.phase += rem;
                    rem = 0;
                  } else {
                    this.acc += x * need;
                    this.wSum += need;
                    const avg = this.acc / this.wSum;
                    const s = Math.max(-1, Math.min(1, avg));
                    this.outBuf[this.outLen++] = s < 0 ? Math.round(s * 32768) : Math.round(s * 32767);
                    if (this.outLen >= TARGET_CHUNK_SAMPLES) {
                      const out = this.outBuf;
                      this.outBuf = new Int16Array(TARGET_CHUNK_SAMPLES);
                      this.outLen = 0;
                      this.port.postMessage(out.buffer, [out.buffer]);
                    }
                    rem -= need;
                    this.acc = 0;
                    this.wSum = 0;
                    this.phase = 0;
                  }
                }
              }
              return true;
            }
          }
          registerProcessor("glide-pcm", GlidePCMProcessor);
        `;

        function sendPCMBuffer(buf) {
          if (!ws || ws.readyState !== WebSocket.OPEN || !buf || !buf.byteLength) return;
          const now = Date.now();
          if (voiceStats.pttDownAt > 0 && voiceStats.firstPcmAt === 0) {
            voiceStats.firstPcmAt = now;
            voiceStats.pttColdStartMs = now - voiceStats.pttDownAt;
          }
          if (voiceStats.lastChunkAt > 0) {
            const gap = now - voiceStats.lastChunkAt;
            voiceStats.sumChunkGapMs += gap;
            voiceStats.gapCount++;
            if (gap > voiceStats.maxChunkGapMs) voiceStats.maxChunkGapMs = gap;
          }
          voiceStats.lastChunkAt = now;
          const sampleCount = buf.byteLength >> 1;
          const i16 = new Int16Array(buf, 0, sampleCount);
          let allZero = sampleCount > 0;
          for (let i = 0; i < sampleCount; i++) {
            const s = i16[i];
            const a = s < 0 ? -s : s;
            if (a !== 0) allZero = false;
            if (a > voiceStats.peakAbs) voiceStats.peakAbs = a;
            if (a >= 32760) voiceStats.clippedSamples++;
            voiceStats.sumSq += s * s;
          }
          voiceStats.chunksSent++;
          voiceStats.bytesSent += buf.byteLength;
          voiceStats.totalSamples += sampleCount;
          if (allZero) voiceStats.zeroChunks++;
          const seq = dictateSeq++;
          const pkt = encodeSeqPCM16(seq, buf);
          dictateUnackedRing.push({ seq, pkt });
          if (dictateUnackedRing.length > DICTATE_RING_MAX_CHUNKS) {
            dictateUnackedRing.shift();
            dictateDropCount++;
          }
          if (ws && ws.readyState === WebSocket.OPEN) {
            ws.send(pkt);
          } else if (pttActive) {
            dictateSyncState = "reconnecting";
            updateDictateSyncUI();
          }
        }
        function pushPreRoll(i16) {
          for (let i = 0; i < i16.length; i++) {
            preRollBuf[preRollWrite] = i16[i];
            preRollWrite = (preRollWrite + 1) % PRE_ROLL_SAMPLES;
            if (preRollFilled < PRE_ROLL_SAMPLES) preRollFilled++;
          }
        }
        function flushPreRoll() {
          if (preRollFilled === 0) return;
          const flushed = preRollFilled;
          const out = new Int16Array(flushed);
          const start = (preRollWrite - flushed + PRE_ROLL_SAMPLES) % PRE_ROLL_SAMPLES;
          for (let i = 0; i < flushed; i++) {
            out[i] = preRollBuf[(start + i) % PRE_ROLL_SAMPLES];
          }
          preRollWrite = 0;
          preRollFilled = 0;
          voiceStats.preRollSamplesFlushed += flushed;
          sendPCMBuffer(out.buffer);
        }
        function clearIdleMicTimer() {
          if (idleMicTimer) { clearTimeout(idleMicTimer); idleMicTimer = null; }
        }
        function scheduleIdleMicRelease(delayMs = IDLE_MIC_RELEASE_MS) {
          clearIdleMicTimer();
          idleMicTimer = setTimeout(() => {
            if (!pttActive) releaseMicStream();
          }, delayMs);
        }
        function releaseMicStream() {
          clearIdleMicTimer();
          try { if (micSource) micSource.disconnect(); } catch {}
          try { if (micStream) micStream.getTracks().forEach((t) => t.stop()); } catch {}
          micSource = null;
          micStream = null;
          preRollWrite = 0;
          preRollFilled = 0;
        }
        function finishAudioEnd(seq) {
          if (pendingEndSeq !== seq) return;
          pendingEndSeq = 0;
          if (pendingEndTimer) { clearTimeout(pendingEndTimer); pendingEndTimer = null; }
          voiceStats.audioEndAt = Date.now();
          send({ type: "audio_end" });
        }
        function ensureMicReady() {
          clearIdleMicTimer();
          if (micReadyPromise) return micReadyPromise;
          micReadyPromise = (async () => {
            if (!audioCtx) {
              audioCtx = new (window.AudioContext || window.webkitAudioContext)();
            }
            if (!audioCtx.audioWorklet) {
              throw new Error("AudioWorklet unavailable in this browser");
            }
            if (audioCtx.state === "suspended") {
              await audioCtx.resume();
            }
            if (!workletLoaded) {
              if (micWorkletURL) { URL.revokeObjectURL(micWorkletURL); micWorkletURL = null; }
              const blob = new Blob([WORKLET_SRC], { type: "application/javascript" });
              micWorkletURL = URL.createObjectURL(blob);
              try {
                await audioCtx.audioWorklet.addModule(micWorkletURL);
                workletLoaded = true;
              } finally {
                if (micWorkletURL) { URL.revokeObjectURL(micWorkletURL); micWorkletURL = null; }
              }
            }
            if (!micNode) {
              micNode = new AudioWorkletNode(audioCtx, "glide-pcm");
              micNode.port.onmessage = (ev) => {
                const data = ev.data;
                if (data && data.type === "flushed") {
                  if (pendingEndSeq === data.seq) finishAudioEnd(data.seq);
                  return;
                }
                const buf = data;
                if (!buf || !buf.byteLength) return;
                if ((pttActive && pttSentStart) || pendingEndSeq !== 0) {
                  sendPCMBuffer(buf);
                } else if (micStream) {
                  pushPreRoll(new Int16Array(buf));
                }
              };
              micMute = audioCtx.createGain();
              micMute.gain.value = 0;
              micNode.connect(micMute);
              micMute.connect(audioCtx.destination);
            }
            const live = micStream && micStream.getTracks().some((t) => t.readyState === "live");
            if (!live) {
              releaseMicStream();
              micStream = await navigator.mediaDevices.getUserMedia({ audio: { ...audioConstraints } });
              micSource = audioCtx.createMediaStreamSource(micStream);
              micSource.connect(micNode);
            }
            voiceStats.inputSampleRate = audioCtx ? audioCtx.sampleRate : 0;
            voiceStats.trackSettings = readTrackSettings(micStream);
          })().finally(() => { micReadyPromise = null; });
          return micReadyPromise;
        }
        async function startPTT(opts = {}) {
          if (pttActive) return;
          if (!navigator.mediaDevices || !navigator.mediaDevices.getUserMedia) {
            showToast("Mic requires HTTPS (Tailscale Serve)", "error");
            return;
          }
          try {
            if (pendingEndSeq !== 0) finishAudioEnd(pendingEndSeq);
            const seq = ++uttSeq;
            resetVoiceStats();
            voiceStats.pttDownAt = Date.now();
            pttActive = true;
            dictateLocked = !!(opts && opts.locked);
            pttSentStart = false;
            dictateSessionId = newDictateSessionId();
            dictateSeq = 0;
            dictateLastAckedSeq = -1;
            dictateDropCount = 0;
            dictateUnackedRing = [];
            dictateCommittedSegments = [];
            dictateCommittedIdSet.clear();
            dictatePartialText = "";
            dictateLastCommitAt = 0;
            dictateStripCollapsed = false;
            dictateSyncState = (ws && ws.readyState === WebSocket.OPEN) ? "synced" : "reconnecting";
            setMacAudioDuck(true);
            startDictateTimer();
            syncPTTButtonUI();
            renderDictateStrip();
            clearIdleMicTimer();
            await ensureMicReady();
            if (!pttActive || uttSeq !== seq) {
              if (micStream && !pttActive) scheduleIdleMicRelease(WARM_IDLE_MIC_RELEASE_MS);
              return;
            }
            send({ type: "audio_start", sessionId: dictateSessionId });
            pttSentStart = true;
            flushPreRoll();
          } catch (err) {
            stopPTT(false);
            showToast("Mic error: " + (err.message || err), "error");
          }
        }
        function stopPTT(commit = true) {
          if (!pttActive) return;
          const now = Date.now();
          voiceStats.pttUpAt = now;
          const hadStart = pttSentStart;
          const seq = uttSeq;
          pttActive = false;
          dictateLocked = false;
          pttSentStart = false;
          pttPendingUnlockTap = false;
          stopDictateTimer();
          setMacAudioDuck(false);
          if (!commit) {
            dictatePartialText = "";
            dictateUnackedRing = [];
          }
          dictateSyncState = "idle";
          syncPTTButtonUI();
          renderDictateStrip();
          if (commit && hadStart) {
            if (micNode && micNode.port && ws && ws.readyState === WebSocket.OPEN) {
              pendingEndSeq = seq;
              pendingEndTimer = setTimeout(() => finishAudioEnd(seq), 50);
              try {
                micNode.port.postMessage({ type: "flush", seq });
              } catch {
                finishAudioEnd(seq);
              }
            } else if (ws && ws.readyState === WebSocket.OPEN) {
              voiceStats.audioEndAt = now;
              send({ type: "audio_end" });
            }
          }
          if (micStream) scheduleIdleMicRelease(WARM_IDLE_MIC_RELEASE_MS);
        }
        function cancelDictation() {
          if (!pttActive) return;
          const hadStart = pttSentStart;
          stopPTT(false);
          if (hadStart) send({ type: "audio_cancel" });
        }
        window.glidePTT = (active, opts) => { if (active) startPTT({ locked: !!(opts && opts.locked) }); else stopPTT(true); };
        window.glideDictateCancel = cancelDictation;
        window.glideDictateDismiss = dismissDictateStrip;
        const ptt = $("ptt-btn");
        ptt.addEventListener("pointerdown", (e) => {
          if (e.button && e.button !== 0) return;
          e.preventDefault();
          try { ptt.setPointerCapture(e.pointerId); } catch {}
          if (pttActive && dictateLocked) {
            pttPendingUnlockTap = true;
            return;
          }
          if (!pttActive) {
            pttPointerDownAt = performance.now();
            pttPendingUnlockTap = false;
            startPTT({ locked: false });
          }
        });
        ptt.addEventListener("pointerup", () => {
          if (pttPendingUnlockTap) {
            pttPendingUnlockTap = false;
            stopPTT(true);
            return;
          }
          if (pttActive && !dictateLocked) {
            const heldMs = performance.now() - pttPointerDownAt;
            if (heldMs < TAP_LOCK_MS) {
              setDictateLocked(true);
            } else {
              stopPTT(true);
            }
          }
        });
        ptt.addEventListener("pointercancel", () => {
          pttPendingUnlockTap = false;
          if (pttActive && !dictateLocked) stopPTT(false);
        });
        ptt.addEventListener("click", (e) => {
          if (e.detail === 0) {
            if (pttActive) stopPTT(true);
            else startPTT({ locked: true });
          }
        });
        $("dictate-stop-btn").onclick = () => stopPTT(true);
        $("dictate-dismiss-btn").onclick = dismissDictateStrip;

        // WebSocket connection + diagnostic state for automated visual feedback loops
        let consecutiveCloseFailures = 0;
        let lastCloseCode = 0;
        let lastMsgAt = 0;
        let lastBinaryAt = 0;
        let framesDecoded = 0;
        let lastReprobeAt = 0;
        Object.defineProperty(window, "__glideState", {
          configurable: true,
          get: () => ({
            wsReadyState: ws ? ws.readyState : -1,
            hasConnectedOnce,
            consecutiveCloseFailures,
            lastCloseCode,
            reconnectDelay,
            lastMsgAt,
            lastBinaryAt,
            framesDecoded,
            tier,
            feedPaused: tier === "paused" || tier === "stats" || tier === "control" || tier === "deck",
            lastVisualTier,
            deckOpen: tier === "deck",
            deckRevision: Deck.getState().revision,
            deckActivePageId: Deck.getState().activePageId,
            deckDockedFullscreen: Deck.getState().docked,
            deckEditMode: Deck.getState().editMode,
            deckSelectedWidgetId: Deck.getState().selectedWidgetId,
            deckUndoCount: Deck.getState().undoCount,
            deckSheetOpen: !$("deck-sheet-backdrop").classList.contains("is-hidden"),
            deckPageCount: Deck.getState().pageCount,
            deckWidgetCount: Deck.getState().widgetCount,
            controlCenterOpen: tier === "control",
            ccSubscribed,
            ccModulesCount: lastCCState && lastCCState.modules ? Object.keys(lastCCState.modules).length : 0,
            dockVisible: dockOpen && !dockCollapsedForIME,
            dockRunningCount: dockState && Array.isArray(dockState.running) ? dockState.running.length : 0,
            dockRecentCount: dockState && Array.isArray(dockState.recent) ? dockState.recent.length : 0,
            appPickerOpen,
            appPickerCount: installedApps.length,
            audioOutEnabled,
            macAudioPackets,
            sysStatsCount,
            lastSysStatsAt,
            statsSort,
            voiceMode,
            dictateActive: pttActive,
            dictateLocked,
            dictateElapsedSec,
            dictateUnackedChunks: dictateUnackedRing.length,
            dictateDropCount,
            dictateSessionId,
            dictateLastAckedSeq,
            dictateCommittedCount: dictateCommittedSegments.length,
            dictatePartialText,
            dictateStripVisible: !$("dictate-strip").classList.contains("hidden"),
            login,
            keepAwake,
            abrBitrateKbps,
            abrRttMs,
            virtualDisplayActive,
            virtualDisplayPreset,
          }),
        });

        // =====================================================================
        // Deck Runtime Module (Phase 3): 24-slot grid, keycaps, sliders, dials,
        // full-screen docked mode, OLED dimming, wake lock, haptics, edge swipe
        // =====================================================================
        const Deck = (() => {
          const CACHE_KEY = "glide_deck_cache_v1";
          const DOCKED_KEY = "glide_deck_docked_v1";
          const DIM_KEY = "glide_deck_dim_v1";
          const PAGE_KEY = "glide_deck_page_v1";
          const SLIDER_THROTTLE_MS = 55;
          const ECHO_SUPPRESS_MS = 300;
          const DOUBLE_TAP_MS = 2000;
          const HOLD_GUARD_MS = 600;
          const LONG_PRESS_MS = 420;
          const RUNNING_DELAY_MS = 180;
          const TOGGLE_ROLLBACK_MS = 2500;
          const IDLE_DIM_MS = 60000;
          const PIXEL_SHIFT_MS = 5 * 60 * 1000;
          const UNDO_MAX = 10;
          const MAX_BYTES = 131072;
          const MAX_PAGES = 12;
          const MAX_WIDGETS_PER_PAGE = 24;
          const MAX_SLOTS_PER_PAGE = 24;
          const MAX_MACRO_STEPS = 16;
          const MAX_DELAY_MS = 5000;
          const ALLOWED_URL_SCHEMES = new Set([
            "http", "https", "raycast", "x-apple.systempreferences", "mailto", "file", "shortcuts",
          ]);
          const PRESET_IDS = ["coding", "windows", "media"];
          const WINDOW_TILE_LAYOUTS = [
            "left", "right", "top", "bottom",
            "top-left", "top-right", "bottom-left", "bottom-right",
            "left-third", "center-third", "right-third",
            "left-two-thirds", "right-two-thirds",
            "center", "maximize", "almost-maximize", "next-display",
          ];
          const CC_PRESETS = [
            ["mute", "toggle", "Mute Toggle"],
            ["appearance", "toggle", "Dark Mode Toggle"],
            ["stagemanager", "toggle", "Stage Manager Toggle"],
            ["lock", "lock", "Lock Mac"],
            ["sleep", "sleep", "Sleep Mac"],
            ["focus", "toggle", "Focus Toggle"],
            ["wifi", "toggle", "Wi-Fi Toggle"],
            ["bluetooth", "toggle", "Bluetooth Toggle"],
          ];
          const MEDIA_KEY_ACTIONS = [
            "playpause", "next", "previous", "rewind", "fastforward", "vol_up", "vol_down", "mic_mute",
          ];
          const KEY_OPTIONS = [
            ..."abcdefghijklmnopqrstuvwxyz".split(""),
            ..."0123456789".split(""),
            ...Array.from({ length: 20 }, (_, i) => `f${i + 1}`),
            "escape", "tab", "space", "return", "delete", "backspace",
            "left", "right", "up", "down",
            "`", "-", "=", "[", "]", "\\", ";", "'", ",", ".", "/",
          ];
          const MACRO_ACTION_TYPES = [
            "hotkey", "textPaste", "shortcut", "windowTile", "ccAction", "mediaKey", "appLaunch", "url", "scroll",
          ];
          const ALL_ACTION_TYPES = [
            "hotkey", "textPaste", "macro", "shortcut", "workflow", "appLaunch", "url",
            "windowTile", "ccAction", "ccSlider", "scroll", "scrub", "mediaKey",
          ];
          const SHIFT_OFFSETS = [[-2, -2], [2, -2], [2, 2], [-2, 2], [0, 0]];
          const REDUCED_MOTION = () => !!(window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches);

          const ACCENTS = {
            coral: "#ff6b4a",
            rose: "#fb7185",
            mint: "#34d399",
            emerald: "#34d399",
            amber: "#fbbf24",
            orange: "#fb923c",
            cyan: "#38bdf8",
            blue: "#60a5fa",
            indigo: "#818cf8",
            violet: "#a78bfa",
            slate: "#a8a298",
            neutral: "#a8a298",
          };
          const EDITOR_SWATCHES = ["coral", "mint", "amber", "violet", "neutral"];

          // Safe inline geometric SVG sprite (~2 KB, zero untrusted interpolation)
          const ICONS = {
            command: '<path d="M18 3a3 3 0 0 0-3 3v12a3 3 0 0 0 3 3 3 3 0 0 0 3-3 3 3 0 0 0-3-3H6a3 3 0 0 0-3 3 3 3 0 0 0 3 3 3 3 0 0 0 3-3V6a3 3 0 0 0-3-3 3 3 0 0 0-3 3 3 3 0 0 0 3 3h12a3 3 0 0 0 3-3 3 3 0 0 0-3-3z"/>',
            search: '<circle cx="11" cy="11" r="7"/><path d="M20 20l-3.5-3.5"/>',
            play: '<polygon points="6 4 20 12 6 20 6 4"/>',
            stop: '<rect x="6" y="6" width="12" height="12" rx="2"/>',
            terminal: '<polyline points="4 17 10 11 4 5"/><line x1="12" y1="19" x2="20" y2="19"/>',
            sidebar: '<rect x="3" y="4" width="18" height="16" rx="2"/><line x1="9" y1="4" x2="9" y2="20"/>',
            git: '<circle cx="6" cy="6" r="2.5"/><circle cx="18" cy="6" r="2.5"/><circle cx="6" cy="18" r="2.5"/><path d="M6 8.5v7M18 8.5c0 4-6 3-12 7"/>',
            code: '<polyline points="16 18 22 12 16 6"/><polyline points="8 6 2 12 8 18"/>',
            comment: '<path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"/>',
            save: '<path d="M19 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h11l5 5v11a2 2 0 0 1-2 2z"/><polyline points="17 21 17 13 7 13 7 21"/><polyline points="7 3 7 8 15 8"/>',
            undo: '<path d="M3 7v6h6"/><path d="M21 17a9 9 0 0 0-9-9 9 9 0 0 0-6 2.3L3 13"/>',
            close: '<line x1="18" y1="6" x2="6" y2="18"/><line x1="6" y1="6" x2="18" y2="18"/>',
            dial: '<circle cx="12" cy="12" r="8"/><line x1="12" y1="12" x2="12" y2="6.5"/>',
            "win-left": '<rect x="3" y="4" width="18" height="16" rx="2"/><rect x="4" y="5" width="8" height="14" rx="1" fill="currentColor" fill-opacity="0.35" stroke="none"/>',
            "win-right": '<rect x="3" y="4" width="18" height="16" rx="2"/><rect x="12" y="5" width="8" height="14" rx="1" fill="currentColor" fill-opacity="0.35" stroke="none"/>',
            maximize: '<polyline points="15 3 21 3 21 9"/><polyline points="9 21 3 21 3 15"/><line x1="21" y1="3" x2="14" y2="10"/><line x1="3" y1="21" x2="10" y2="14"/>',
            center: '<rect x="7" y="7" width="10" height="10" rx="2"/><path d="M3 8V5a2 2 0 0 1 2-2h3M21 8V5a2 2 0 0 0-2-2h-3M3 16v3a2 2 0 0 0 2 2h3M21 16v3a2 2 0 0 1-2 2h-3"/>',
            "corner-tl": '<rect x="3" y="4" width="18" height="16" rx="2"/><rect x="4" y="5" width="8" height="7" rx="1" fill="currentColor" fill-opacity="0.38" stroke="none"/>',
            "corner-tr": '<rect x="3" y="4" width="18" height="16" rx="2"/><rect x="12" y="5" width="8" height="7" rx="1" fill="currentColor" fill-opacity="0.38" stroke="none"/>',
            display: '<rect x="2" y="3" width="20" height="14" rx="2"/><line x1="8" y1="21" x2="16" y2="21"/><line x1="12" y1="17" x2="12" y2="21"/>',
            layers: '<polygon points="12 2 2 7 12 12 22 7 12 2"/><polyline points="2 17 12 22 22 17"/><polyline points="2 12 12 17 22 12"/>',
            "arrow-left": '<line x1="19" y1="12" x2="5" y2="12"/><polyline points="12 19 5 12 12 5"/>',
            "arrow-right": '<line x1="5" y1="12" x2="19" y2="12"/><polyline points="12 5 19 12 12 19"/>',
            grid: '<rect x="3" y="3" width="7" height="7" rx="1"/><rect x="14" y="3" width="7" height="7" rx="1"/><rect x="14" y="14" width="7" height="7" rx="1"/><rect x="3" y="14" width="7" height="7" rx="1"/>',
            "eye-off": '<path d="M17.94 17.94A10.94 10.94 0 0 1 12 20c-7 0-11-8-11-8a18.5 18.5 0 0 1 5.06-5.94M9.9 4.24A9.12 9.12 0 0 1 12 4c7 0 11 8 11 8a18.5 18.5 0 0 1-2.16 3.19"/><line x1="1" y1="1" x2="23" y2="23"/>',
            workflow: '<circle cx="5" cy="6" r="2.5"/><circle cx="19" cy="18" r="2.5"/><path d="M7.5 6h5a3 3 0 0 1 3 3v6a3 3 0 0 0 1 2.2"/>',
            power: '<path d="M18.36 6.64a9 9 0 1 1-12.73 0"/><line x1="12" y1="2" x2="12" y2="12"/>',
            volume: '<polygon points="11 5 6 9 2 9 2 15 6 15 11 19 11 5"/><path d="M15.5 8.5a5 5 0 0 1 0 7M19 5a9.5 9.5 0 0 1 0 14"/>',
            mute: '<polygon points="11 5 6 9 2 9 2 15 6 15 11 19 11 5"/><line x1="22" y1="9" x2="16" y2="15"/><line x1="16" y1="9" x2="22" y2="15"/>',
            sun: '<circle cx="12" cy="12" r="4"/><path d="M12 2v3M12 19v3M4.93 4.93l2.12 2.12M16.95 16.95l2.12 2.12M2 12h3M19 12h3M4.93 19.07l2.12-2.12M16.95 7.05l2.12-2.12"/>',
            moon: '<path d="M21 12.79A9 9 0 1 1 11.21 3 7 7 0 0 0 21 12.79z"/>',
            "mic-off": '<line x1="1" y1="1" x2="23" y2="23"/><path d="M9 9v3a3 3 0 0 0 5.12 2.12M15 9.34V4a3 3 0 0 0-5.94-.6"/><path d="M17 16.95A7 7 0 0 1 5 12v-2m14 0v2c0 .65-.09 1.28-.24 1.88"/><line x1="12" y1="19" x2="12" y2="23"/><line x1="8" y1="23" x2="16" y2="23"/>',
            prev: '<polygon points="19 20 9 12 19 4 19 20"/><line x1="5" y1="19" x2="5" y2="5"/>',
            next: '<polygon points="5 4 15 12 5 20 5 4"/><line x1="19" y1="5" x2="19" y2="19"/>',
            lock: '<rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/>',
          };

          let config = null;
          let revision = 0;
          let etag = "";
          let micMuted = null;
          let activePageId = null;
          let syncStatus = "cached"; // synced | syncing | offline | cached
          let reqSeq = 0;
          let docked = false;
          let dimMode = "normal"; // normal | dim | black
          let idleDimTimer = null;
          let pixelShiftTimer = null;
          let pixelShiftIdx = 0;
          let wakeLockSentinel = null;
          let lastDetentHapticAt = 0;
          let chromeShown = false;

          // Phase 4 Edit Mode state
          let editMode = false;
          let selectedWidgetId = null;
          let swapSourceId = null;
          let undoStack = []; // last UNDO_MAX deep-cloned DeckStoreConfig snapshots
          let saveTimer = null;
          let saveInFlightReqId = null;
          let pendingConflict = null; // { serverRevision, serverEtag, serverState }
          let activeSheetKind = null; // "add" | "props" | "reset" | "conflict" | null
          let captureBTKeyHandler = null;
          let activeShortcutDatalist = null;

          const pendingActions = new Map(); // reqId -> { widgetId, slot, confirmed, runTimer, rollbackTimer, prevToggle }
          const armedWidgets = new Map(); // widgetId -> timer
          const sliderSuppressUntil = {}; // widgetId -> timestamp ms
          const sliderTimers = {}; // widgetId -> timer id
          const sliderValues = {}; // widgetId -> 0..1
          const dialAngles = {}; // widgetId -> degrees
          const toggleState = {}; // widgetId -> bool
          const toggleSuppressUntil = {}; // widgetId -> timestamp ms
          const widgetEls = new Map(); // widgetId -> tile DOM el

          function haptic(pattern) {
            try { if (navigator.vibrate) navigator.vibrate(pattern); } catch {}
          }
          function detentHaptic() {
            const now = performance.now();
            if (now - lastDetentHapticAt >= 40) {
              lastDetentHapticAt = now;
              haptic(5);
            }
          }

          function deckIcon(name) {
            const key = String(name || "").toLowerCase();
            if (Object.prototype.hasOwnProperty.call(ICONS, key)) {
              const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
              svg.setAttribute("viewBox", "0 0 24 24");
              svg.setAttribute("fill", "none");
              svg.setAttribute("stroke", "currentColor");
              svg.setAttribute("stroke-width", "1.9");
              svg.setAttribute("stroke-linecap", "round");
              svg.setAttribute("stroke-linejoin", "round");
              svg.setAttribute("aria-hidden", "true");
              svg.innerHTML = ICONS[key]; // static trusted SVG path literals only
              return svg;
            }
            const span = document.createElement("span");
            span.textContent = String(name || "◆").slice(0, 2);
            return span;
          }

          function orientBucket() {
            return window.innerWidth > window.innerHeight ? "landscape" : "portrait";
          }

          function loadCache() {
            try {
              const raw = localStorage.getItem(CACHE_KEY);
              if (raw) {
                const c = JSON.parse(raw);
                if (c && c.config && Array.isArray(c.config.profiles)) {
                  config = c.config;
                  revision = Number(c.revision || 0);
                  etag = String(c.etag || "");
                  if (typeof c.micMuted === "boolean") micMuted = c.micMuted;
                }
              }
            } catch {}
            try {
              const p = localStorage.getItem(PAGE_KEY);
              if (p) activePageId = p;
            } catch {}
            try {
              const dm = localStorage.getItem(DIM_KEY);
              if (dm === "dim" || dm === "black" || dm === "normal") dimMode = dm;
            } catch {}
          }

          function saveCache() {
            try {
              localStorage.setItem(CACHE_KEY, JSON.stringify({ revision, etag, config, micMuted }));
            } catch {}
          }

          function loadDockedPref() {
            try {
              const raw = localStorage.getItem(DOCKED_KEY);
              if (!raw) return false;
              const obj = JSON.parse(raw);
              return !!(obj && obj[orientBucket()]);
            } catch { return false; }
          }

          function saveDockedPref(val) {
            try {
              const raw = localStorage.getItem(DOCKED_KEY);
              const obj = raw ? JSON.parse(raw) : {};
              obj[orientBucket()] = !!val;
              localStorage.setItem(DOCKED_KEY, JSON.stringify(obj));
            } catch {}
          }

          function setSyncBadge(status, label) {
            syncStatus = status;
            const el = $("deck-sync");
            if (!el) return;
            el.className = status === "synced" ? "" : status;
            el.textContent = label || (status === "synced" ? "Synced" : status === "syncing" ? "Syncing…" : status === "offline" ? "Offline" : status === "conflict" ? "Conflict!" : "Cached");
          }

          function cloneConfig(c) {
            return c ? JSON.parse(JSON.stringify(c)) : null;
          }

          function pushUndo() {
            if (!config) return;
            undoStack.push(cloneConfig(config));
            if (undoStack.length > UNDO_MAX) undoStack.shift();
            updateEditChrome();
          }

          function undoLast(showFeedback = true) {
            if (!undoStack.length) return;
            const prev = undoStack.pop();
            if (!prev) return;
            config = prev;
            config.updatedAt = new Date().toISOString();
            selectedWidgetId = null;
            swapSourceId = null;
            saveCache();
            renderAll();
            updateEditChrome();
            scheduleSave(true);
            if (showFeedback) showToast("Reverted change", "undo", 1800);
          }

          function uid(prefix) {
            return `${prefix}-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 7)}`;
          }

          function pageSlots(page) {
            if (!page || !Array.isArray(page.widgets)) return 0;
            return page.widgets.reduce((sum, w) => sum + ((w.span && w.span.w) || 1) * ((w.span && w.span.h) || 1), 0);
          }

          function allowedSpansForKind(kind) {
            if (kind === "slider") return [[2, 1], [3, 1], [1, 2], [2, 2], [1, 1]];
            if (kind === "dial") return [[1, 1], [2, 1], [1, 2], [2, 2]];
            return [[1, 1], [2, 1], [1, 2], [2, 2]];
          }

          function isValidURL(raw) {
            const trimmed = String(raw || "").trim();
            if (!trimmed) return false;
            try {
              const u = new URL(trimmed);
              const sch = (u.protocol || "").replace(/:$/, "").toLowerCase();
              return ALLOWED_URL_SCHEMES.has(sch);
            } catch {
              return false;
            }
          }

          function validateActionClient(a, depth = 0) {
            if (!a || typeof a !== "object") return "Action missing.";
            switch (a.type) {
              case "hotkey":
                if (!String(a.chord || "").trim()) return "Hotkey chord cannot be empty.";
                if (a.repeatCount !== undefined && a.repeatCount !== null) {
                  const rc = Number(a.repeatCount);
                  if (!Number.isInteger(rc) || rc < 1 || rc > 32) return "Repeat count must be 1–32.";
                }
                return null;
              case "textPaste":
                if (a.mode !== "paste" && a.mode !== "type") return "Text mode must be paste or type.";
                return null;
              case "macro": {
                if (depth >= 1) return "Nested macros are not allowed.";
                const steps = Array.isArray(a.steps) ? a.steps : [];
                if (steps.length > MAX_MACRO_STEPS) return `Macro exceeds ${MAX_MACRO_STEPS} steps.`;
                for (let i = 0; i < steps.length; i++) {
                  const s = steps[i];
                  const d = s.delayMs;
                  if (d !== undefined && d !== null && (!Number.isFinite(Number(d)) || Number(d) < 0 || Number(d) > MAX_DELAY_MS)) {
                    return `Step ${i + 1} delayMs must be 0–${MAX_DELAY_MS}.`;
                  }
                  const err = validateActionClient(s.action, depth + 1);
                  if (err) return `Step ${i + 1}: ${err}`;
                }
                return null;
              }
              case "shortcut":
                return String(a.name || "").trim() ? null : "Shortcut name is required.";
              case "workflow":
                return String(a.workflowId || "").trim() ? null : "Workflow ID is required.";
              case "appLaunch":
                return (String(a.name || "").trim() || String(a.bundleId || "").trim()) ? null : "App name or bundle ID required.";
              case "url":
                return isValidURL(a.url) ? null : `URL must use allowed scheme: ${[...ALLOWED_URL_SCHEMES].join(", ")}.`;
              case "windowTile":
                return String(a.layout || "").trim() ? null : "Window layout is required.";
              case "ccAction":
                return (String(a.module || "").trim() && String(a.action || "").trim()) ? null : "Control Center module and action required.";
              case "ccSlider":
                return ["volume", "brightness", "kbdbrightness"].includes(String(a.module || "").toLowerCase())
                  ? null : "Slider module must be volume, brightness, or kbdbrightness.";
              case "scroll":
                if (!["vertical", "horizontal"].includes(a.axis)) return "Invalid scroll axis.";
                if (!Number.isInteger(Number(a.delta)) || Number(a.delta) === 0) return "Scroll delta must be a non-zero integer.";
                return null;
              case "scrub":
                if (!String(a.stepChordBack || "").trim() || !String(a.stepChordFwd || "").trim()) return "Scrub back/forward chords required.";
                return null;
              case "mediaKey":
                return MEDIA_KEY_ACTIONS.includes(String(a.action || "").toLowerCase()) ? null : "Invalid media key action.";
              default:
                return `Unsupported action type: ${a.type}`;
            }
          }

          function validateConfigSize(cfg) {
            try {
              const raw = JSON.stringify(cfg);
              const bytes = typeof TextEncoder !== "undefined" ? new TextEncoder().encode(raw).length : raw.length;
              return bytes <= MAX_BYTES ? null : `Deck exceeds 128 KB limit (${bytes} bytes).`;
            } catch {
              return "Failed to serialize deck config.";
            }
          }

          function scheduleSave(immediate = false) {
            if (!config) return;
            const sizeErr = validateConfigSize(config);
            if (sizeErr) {
              showToast(sizeErr, "error", 3500);
              return;
            }
            saveCache();
            if (!ws || ws.readyState !== WebSocket.OPEN) {
              setSyncBadge("offline", "Offline");
              return;
            }
            setSyncBadge("syncing", "Syncing…");
            if (saveTimer) clearTimeout(saveTimer);
            const run = () => {
              saveTimer = null;
              const reqId = `dsave-${Date.now()}-${++reqSeq}`;
              saveInFlightReqId = reqId;
              const payload = cloneConfig(config);
              payload.updatedAt = new Date().toISOString();
              send({ type: "deck_save", reqId, baseRevision: revision, config: payload });
            };
            if (immediate) run();
            else saveTimer = setTimeout(run, 180);
          }

          function findWidget(widgetId) {
            const pages = getPages();
            for (const p of pages) {
              if (!Array.isArray(p.widgets)) continue;
              const idx = p.widgets.findIndex((w) => w.id === widgetId);
              if (idx >= 0) return { page: p, index: idx, widget: p.widgets[idx] };
            }
            return null;
          }

          function normalizePageOrders(page) {
            if (!page || !Array.isArray(page.widgets)) return;
            const sorted = page.widgets.slice().sort((a, b) => (a.order || 0) - (b.order || 0));
            sorted.forEach((w, i) => { w.order = i; });
            page.widgets = sorted;
          }

          function swapWidgets(idA, idB) {
            if (!idA || !idB || idA === idB) return false;
            const page = getActivePage();
            if (!page || !Array.isArray(page.widgets)) return false;
            const a = page.widgets.find((w) => w.id === idA);
            const b = page.widgets.find((w) => w.id === idB);
            if (!a || !b) return false;
            pushUndo();
            normalizePageOrders(page);
            const tmp = a.order;
            a.order = b.order;
            b.order = tmp;
            delete a.pos;
            delete b.pos;
            a.updatedAt = new Date().toISOString();
            b.updatedAt = new Date().toISOString();
            normalizePageOrders(page);
            swapSourceId = null;
            selectedWidgetId = idA;
            renderAll();
            updateEditChrome();
            scheduleSave(false);
            showToast(`Swapped ${a.title} ↔ ${b.title}`, "saved", 5000, { label: "Undo", onClick: () => undoLast(true) });
            return true;
          }

          function resizeWidget(widgetId, nw, nh) {
            const found = findWidget(widgetId);
            if (!found) return;
            const { page, widget } = found;
            const curSlots = (widget.span ? widget.span.w * widget.span.h : 1);
            const nextSlots = nw * nh;
            const usedWithout = pageSlots(page) - curSlots;
            if (usedWithout + nextSlots > MAX_SLOTS_PER_PAGE) {
              showToast(`Page full (${usedWithout + nextSlots}/${MAX_SLOTS_PER_PAGE} slots)`, "limit", 2800);
              return;
            }
            pushUndo();
            widget.span = { w: nw, h: nh };
            delete widget.pos;
            widget.updatedAt = new Date().toISOString();
            renderAll();
            updateEditChrome();
            scheduleSave(false);
            showToast(`Resized ${widget.title} to ${nw}×${nh}`, "edit", 5000, { label: "Undo", onClick: () => undoLast(true) });
          }

          function duplicateWidget(widgetId) {
            const found = findWidget(widgetId);
            if (!found) return;
            const { page, widget } = found;
            if (page.widgets.length >= MAX_WIDGETS_PER_PAGE) {
              showToast(`Max ${MAX_WIDGETS_PER_PAGE} widgets per page`, "limit", 2800);
              return;
            }
            const need = (widget.span ? widget.span.w * widget.span.h : 1);
            if (pageSlots(page) + need > MAX_SLOTS_PER_PAGE) {
              showToast(`Not enough slots (${pageSlots(page) + need}/${MAX_SLOTS_PER_PAGE})`, "limit", 2800);
              return;
            }
            pushUndo();
            const copy = cloneConfig(widget);
            copy.id = uid("w");
            copy.title = `${widget.title} Copy`.slice(0, 32);
            copy.order = page.widgets.length;
            delete copy.pos;
            copy.updatedAt = new Date().toISOString();
            page.widgets.push(copy);
            normalizePageOrders(page);
            selectedWidgetId = copy.id;
            renderAll();
            updateEditChrome();
            scheduleSave(false);
            showToast(`Duplicated ${widget.title}`, "edit", 5000, { label: "Undo", onClick: () => undoLast(true) });
          }

          function deleteWidget(widgetId) {
            const found = findWidget(widgetId);
            if (!found) return;
            const { page, index, widget } = found;
            pushUndo();
            page.widgets.splice(index, 1);
            normalizePageOrders(page);
            if (selectedWidgetId === widgetId) selectedWidgetId = null;
            if (swapSourceId === widgetId) swapSourceId = null;
            renderAll();
            updateEditChrome();
            scheduleSave(false);
            showToast(`Deleted ${widget.title}`, "edit", 5000, { label: "Undo", onClick: () => undoLast(true) });
          }

          function openSheet(kind, title, bodyNode) {
            activeSheetKind = kind;
            captureBTKeyHandler = null;
            $("deck-sheet-title").textContent = title;
            $("deck-sheet-body").replaceChildren(bodyNode);
            $("deck-sheet-backdrop").classList.remove("is-hidden");
            history.pushState({ glideDrawer: "deckSheet" }, "");
          }

          function closeSheet() {
            activeSheetKind = null;
            captureBTKeyHandler = null;
            activeShortcutDatalist = null;
            $("deck-sheet-backdrop").classList.add("is-hidden");
          }

          function refreshShortcutsDatalist() {
            if (!activeShortcutDatalist) return;
            const frag = document.createDocumentFragment();
            for (const s of shortcutNames) {
              const opt = document.createElement("option");
              opt.value = s;
              frag.appendChild(opt);
            }
            activeShortcutDatalist.replaceChildren(frag);
          }

          function mkEl(tag, cls, text) {
            const el = document.createElement(tag);
            if (cls) el.className = cls;
            if (text !== undefined && text !== null) el.textContent = String(text);
            return el;
          }

          function mkLabeled(label, control) {
            const wrap = mkEl("div", "ds-field");
            wrap.appendChild(mkEl("span", "ds-label", label));
            wrap.appendChild(control);
            return wrap;
          }

          function formatCapturedChord(e) {
            const mods = [];
            if (e.metaKey) mods.push("cmd");
            if (e.altKey) mods.push("opt");
            if (e.ctrlKey) mods.push("ctrl");
            if (e.shiftKey) mods.push("shift");
            const k = e.key;
            if (["Meta", "Alt", "Control", "Shift"].includes(k)) return null;
            const keyMap = {
              Escape: "escape", Enter: "return", Tab: "tab", Backspace: "backspace", Delete: "delete",
              ArrowLeft: "left", ArrowRight: "right", ArrowUp: "up", ArrowDown: "down", " ": "space",
            };
            let mapped = keyMap[k];
            if (!mapped && /^F([1-9]|1[0-9]|20)$/i.test(k)) mapped = k.toLowerCase();
            if (!mapped && k.length === 1) mapped = k.toLowerCase();
            if (!mapped) return null;
            return [...mods, mapped].join("+");
          }

          function parseChord(chord) {
            const parts = String(chord || "").toLowerCase().split("+").map((x) => x.trim()).filter(Boolean);
            const mods = new Set();
            let key = "a";
            for (const p of parts) {
              if (p === "cmd" || p === "command" || p === "meta") mods.add("cmd");
              else if (p === "opt" || p === "option" || p === "alt") mods.add("opt");
              else if (p === "ctrl" || p === "control") mods.add("ctrl");
              else if (p === "shift") mods.add("shift");
              else key = p;
            }
            return { mods, key };
          }

          function defaultActionForType(type) {
            switch (type) {
              case "hotkey": return { type: "hotkey", chord: "cmd+k" };
              case "textPaste": return { type: "textPaste", text: "", mode: "paste" };
              case "macro": return { type: "macro", steps: [{ action: { type: "hotkey", chord: "cmd+c" }, delayMs: 80 }], continueOnError: false };
              case "shortcut": return { type: "shortcut", name: shortcutNames[0] || "Glide Focus" };
              case "workflow": return { type: "workflow", workflowId: "split focus" };
              case "appLaunch": return { type: "appLaunch", name: "Terminal", bundleId: "com.apple.Terminal", focusOnly: false };
              case "url": return { type: "url", url: "https://example.com" };
              case "windowTile": return { type: "windowTile", layout: "left" };
              case "ccAction": return { type: "ccAction", module: "mute", action: "toggle" };
              case "ccSlider": return { type: "ccSlider", module: "volume", min: 0, max: 1, step: 0.02, throttleMs: 55 };
              case "scroll": return { type: "scroll", axis: "vertical", delta: 3, units: "line" };
              case "scrub": return { type: "scrub", target: "timeline", stepChordBack: "left", stepChordFwd: "right", sensitivity: 1.0 };
              case "mediaKey": return { type: "mediaKey", action: "playpause" };
              default: return { type: "hotkey", chord: "cmd+k" };
            }
          }

          function buildActionEditor(actionObj, allowMacro, onChange) {
            const box = mkEl("div", "ds-field");
            const renderInner = () => {
              const frag = document.createDocumentFragment();
              const type = actionObj.type;

              if (type === "hotkey") {
                const parsed = parseChord(actionObj.chord);
                const syncChord = () => {
                  const arr = [];
                  for (const m of ["cmd", "opt", "ctrl", "shift"]) if (parsed.mods.has(m)) arr.push(m);
                  arr.push(parsed.key);
                  actionObj.chord = arr.join("+");
                  preview.textContent = actionObj.chord;
                  if (onChange) onChange();
                };
                const modRow = mkEl("div", "ds-mod-row");
                const modLabels = [["cmd", "⌘"], ["opt", "⌥"], ["ctrl", "⌃"], ["shift", "⇧"]];
                const modBtns = {};
                for (const [m, sym] of modLabels) {
                  const mb = mkEl("button", "kbtn mod" + (parsed.mods.has(m) ? " on" : ""), sym);
                  mb.type = "button";
                  mb.onclick = () => {
                    if (parsed.mods.has(m)) parsed.mods.delete(m); else parsed.mods.add(m);
                    mb.classList.toggle("on", parsed.mods.has(m));
                    syncChord();
                  };
                  modBtns[m] = mb;
                  modRow.appendChild(mb);
                }
                const capBtn = mkEl("button", "ds-mini-btn ds-capture-btn", "Capture BT Key");
                capBtn.type = "button";
                capBtn.onclick = () => {
                  if (captureBTKeyHandler) {
                    captureBTKeyHandler = null;
                    capBtn.classList.remove("on");
                    capBtn.textContent = "Capture BT Key";
                    return;
                  }
                  capBtn.classList.add("on");
                  capBtn.textContent = "Press key…";
                  captureBTKeyHandler = (e) => {
                    e.preventDefault();
                    e.stopPropagation();
                    const chord = formatCapturedChord(e);
                    if (!chord) return true;
                    const p = parseChord(chord);
                    parsed.mods.clear();
                    for (const m of p.mods) parsed.mods.add(m);
                    parsed.key = p.key;
                    for (const [m] of modLabels) modBtns[m].classList.toggle("on", parsed.mods.has(m));
                    keySel.value = p.key;
                    syncChord();
                    captureBTKeyHandler = null;
                    capBtn.classList.remove("on");
                    capBtn.textContent = "Capture BT Key";
                    return true;
                  };
                };
                modRow.appendChild(capBtn);
                frag.appendChild(mkLabeled("Modifiers", modRow));

                const keySel = mkEl("select", "ds-select");
                for (const k of KEY_OPTIONS) {
                  const o = mkEl("option", "", k);
                  o.value = k;
                  keySel.appendChild(o);
                }
                if (!KEY_OPTIONS.includes(parsed.key)) {
                  const o = mkEl("option", "", parsed.key);
                  o.value = parsed.key;
                  keySel.appendChild(o);
                }
                keySel.value = parsed.key;
                keySel.onchange = () => { parsed.key = keySel.value; syncChord(); };

                const repInp = mkEl("input", "ds-input");
                repInp.type = "number"; repInp.min = "1"; repInp.max = "32"; repInp.placeholder = "1";
                if (actionObj.repeatCount) repInp.value = String(actionObj.repeatCount);
                repInp.oninput = () => {
                  const v = parseInt(repInp.value, 10);
                  if (Number.isInteger(v) && v >= 1) actionObj.repeatCount = v;
                  else delete actionObj.repeatCount;
                };
                const row2 = mkEl("div", "ds-grid-2");
                row2.appendChild(mkLabeled("Key", keySel));
                row2.appendChild(mkLabeled("Repeat (1–32)", repInp));
                frag.appendChild(row2);

                const preview = mkEl("div", "ds-note", actionObj.chord || "cmd+k");
                frag.appendChild(preview);
              } else if (type === "textPaste") {
                const ta = mkEl("textarea", "ds-textarea");
                ta.value = actionObj.text || "";
                ta.placeholder = "Text to paste or type…";
                ta.oninput = () => { actionObj.text = ta.value; };
                frag.appendChild(mkLabeled("Text", ta));
                const modeRow = mkEl("div", "ds-row");
                const bPaste = mkEl("button", "deck-edit-pill" + (actionObj.mode !== "type" ? " primary" : ""), "Paste (⌘V)");
                const bType = mkEl("button", "deck-edit-pill" + (actionObj.mode === "type" ? " primary" : ""), "Type chars");
                bPaste.type = "button"; bType.type = "button";
                bPaste.onclick = () => { actionObj.mode = "paste"; bPaste.classList.add("primary"); bType.classList.remove("primary"); };
                bType.onclick = () => { actionObj.mode = "type"; bType.classList.add("primary"); bPaste.classList.remove("primary"); };
                modeRow.appendChild(bPaste); modeRow.appendChild(bType);
                frag.appendChild(mkLabeled("Mode", modeRow));
              } else if (type === "macro" && allowMacro) {
                if (!Array.isArray(actionObj.steps)) actionObj.steps = [];
                const contLbl = mkEl("label", "ds-row");
                const contChk = document.createElement("input");
                contChk.type = "checkbox";
                contChk.checked = !!actionObj.continueOnError;
                contChk.onchange = () => { actionObj.continueOnError = contChk.checked; };
                contLbl.appendChild(contChk);
                contLbl.appendChild(mkEl("span", "ds-label", "Continue on step error"));
                frag.appendChild(contLbl);

                actionObj.steps.forEach((step, idx) => {
                  const card = mkEl("div", "ds-macro-step");
                  const hdr = mkEl("div", "ds-macro-hdr");
                  hdr.appendChild(mkEl("span", "ds-label", `#${idx + 1}`));
                  const stSel = mkEl("select", "ds-select");
                  for (const t of MACRO_ACTION_TYPES) {
                    const o = mkEl("option", "", t);
                    o.value = t;
                    stSel.appendChild(o);
                  }
                  stSel.value = step.action && MACRO_ACTION_TYPES.includes(step.action.type) ? step.action.type : "hotkey";
                  stSel.onchange = () => {
                    step.action = defaultActionForType(stSel.value);
                    renderInner();
                  };
                  const delayInp = mkEl("input", "ds-input");
                  delayInp.type = "number"; delayInp.min = "0"; delayInp.max = String(MAX_DELAY_MS);
                  delayInp.style.cssText = "width:74px;padding:5px 7px;font-size:11px;";
                  delayInp.title = "Delay ms (0–5000)";
                  delayInp.placeholder = "ms";
                  delayInp.value = String(step.delayMs ?? 0);
                  delayInp.oninput = () => {
                    const n = parseInt(delayInp.value, 10);
                    step.delayMs = Number.isFinite(n) ? n : 0;
                  };
                  const upB = mkEl("button", "ds-mini-btn", "↑"); upB.type = "button";
                  upB.disabled = idx === 0;
                  upB.onclick = () => {
                    const t = actionObj.steps[idx - 1];
                    actionObj.steps[idx - 1] = actionObj.steps[idx];
                    actionObj.steps[idx] = t;
                    renderInner();
                  };
                  const dnB = mkEl("button", "ds-mini-btn", "↓"); dnB.type = "button";
                  dnB.disabled = idx === actionObj.steps.length - 1;
                  dnB.onclick = () => {
                    const t = actionObj.steps[idx + 1];
                    actionObj.steps[idx + 1] = actionObj.steps[idx];
                    actionObj.steps[idx] = t;
                    renderInner();
                  };
                  const delB = mkEl("button", "ds-mini-btn danger", "×"); delB.type = "button";
                  delB.onclick = () => { actionObj.steps.splice(idx, 1); renderInner(); };
                  hdr.appendChild(stSel); hdr.appendChild(delayInp);
                  hdr.appendChild(upB); hdr.appendChild(dnB); hdr.appendChild(delB);
                  card.appendChild(hdr);
                  card.appendChild(buildActionEditor(step.action, false, onChange));
                  frag.appendChild(card);
                });

                const addStepBtn = mkEl("button", "deck-edit-pill", `+ Step (${actionObj.steps.length}/${MAX_MACRO_STEPS})`);
                addStepBtn.type = "button";
                addStepBtn.disabled = actionObj.steps.length >= MAX_MACRO_STEPS;
                addStepBtn.onclick = () => {
                  if (actionObj.steps.length >= MAX_MACRO_STEPS) return;
                  actionObj.steps.push({ action: { type: "hotkey", chord: "return" }, delayMs: 80 });
                  renderInner();
                };
                frag.appendChild(addStepBtn);
              } else if (type === "shortcut") {
                const nameInp = mkEl("input", "ds-input");
                nameInp.value = actionObj.name || "";
                nameInp.placeholder = "Apple Shortcut name…";
                const dl = document.createElement("datalist");
                dl.id = "deck-shortcut-datalist";
                activeShortcutDatalist = dl;
                refreshShortcutsDatalist();
                nameInp.setAttribute("list", dl.id);
                nameInp.oninput = () => { actionObj.name = nameInp.value; };
                const inInp = mkEl("input", "ds-input");
                inInp.value = actionObj.input || "";
                inInp.placeholder = "Optional input text";
                inInp.oninput = () => {
                  if (inInp.value) actionObj.input = inInp.value;
                  else delete actionObj.input;
                };
                frag.appendChild(mkLabeled("Shortcut Name", nameInp));
                frag.appendChild(dl);
                frag.appendChild(mkLabeled("Input (optional)", inInp));
                if (!shortcutNames.length) send({ type: "shortcuts_list" });
              } else if (type === "workflow") {
                const idInp = mkEl("input", "ds-input");
                idInp.value = actionObj.workflowId || "";
                idInp.placeholder = "Saved workflow id/name…";
                idInp.oninput = () => { actionObj.workflowId = idInp.value; };
                const argInp = mkEl("input", "ds-input");
                argInp.value = actionObj.arg || "";
                argInp.placeholder = "Optional argument";
                argInp.oninput = () => {
                  if (argInp.value) actionObj.arg = argInp.value;
                  else delete actionObj.arg;
                };
                frag.appendChild(mkLabeled("Workflow ID", idInp));
                frag.appendChild(mkLabeled("Arg (optional)", argInp));
              } else if (type === "appLaunch") {
                const nInp = mkEl("input", "ds-input");
                nInp.value = actionObj.name || "";
                nInp.placeholder = "e.g. Visual Studio Code";
                nInp.oninput = () => { actionObj.name = nInp.value; };
                const bInp = mkEl("input", "ds-input");
                bInp.value = actionObj.bundleId || "";
                bInp.placeholder = "Optional bundleId (e.g. com.apple.Terminal)";
                bInp.oninput = () => {
                  if (bInp.value.trim()) actionObj.bundleId = bInp.value.trim();
                  else delete actionObj.bundleId;
                };
                const fl = mkEl("label", "ds-row");
                const fc = document.createElement("input");
                fc.type = "checkbox"; fc.checked = !!actionObj.focusOnly;
                fc.onchange = () => { actionObj.focusOnly = fc.checked; };
                fl.appendChild(fc); fl.appendChild(mkEl("span", "ds-label", "Focus only (don't launch)"));
                frag.appendChild(mkLabeled("App Name", nInp));
                frag.appendChild(mkLabeled("Bundle ID", bInp));
                frag.appendChild(fl);
              } else if (type === "url") {
                const uInp = mkEl("input", "ds-input");
                uInp.type = "url";
                uInp.value = actionObj.url || "";
                uInp.placeholder = "https://…, raycast://…, shortcuts://…";
                const note = mkEl("div", "ds-note", `Allowed: ${[...ALLOWED_URL_SCHEMES].join(", ")}`);
                uInp.oninput = () => { actionObj.url = uInp.value; };
                frag.appendChild(mkLabeled("URL", uInp));
                frag.appendChild(note);
              } else if (type === "windowTile") {
                const sel = mkEl("select", "ds-select");
                for (const l of WINDOW_TILE_LAYOUTS) {
                  const o = mkEl("option", "", l); o.value = l; sel.appendChild(o);
                }
                sel.value = WINDOW_TILE_LAYOUTS.includes(actionObj.layout) ? actionObj.layout : "left";
                sel.onchange = () => { actionObj.layout = sel.value; };
                const appInp = mkEl("input", "ds-input");
                appInp.value = actionObj.appName || "";
                appInp.placeholder = "Frontmost window (optional app name)";
                appInp.oninput = () => {
                  if (appInp.value.trim()) actionObj.appName = appInp.value.trim();
                  else delete actionObj.appName;
                };
                frag.appendChild(mkLabeled("Layout", sel));
                frag.appendChild(mkLabeled("App (optional)", appInp));
              } else if (type === "ccAction") {
                const preSel = mkEl("select", "ds-select");
                const customOpt = mkEl("option", "", "Custom…"); customOpt.value = ""; preSel.appendChild(customOpt);
                for (const [m, act, lbl] of CC_PRESETS) {
                  const o = mkEl("option", "", `${lbl} (${m}.${act})`);
                  o.value = `${m}.${act}`;
                  preSel.appendChild(o);
                }
                const curKey = `${String(actionObj.module || "").toLowerCase()}.${String(actionObj.action || "").toLowerCase()}`;
                preSel.value = CC_PRESETS.some(([m, a]) => `${m}.${a}` === curKey) ? curKey : "";
                const mInp = mkEl("input", "ds-input");
                mInp.value = actionObj.module || "";
                mInp.oninput = () => { actionObj.module = mInp.value; };
                const aInp = mkEl("input", "ds-input");
                aInp.value = actionObj.action || "";
                aInp.oninput = () => { actionObj.action = aInp.value; };
                preSel.onchange = () => {
                  if (!preSel.value) return;
                  const [pm, pa] = preSel.value.split(".");
                  actionObj.module = pm; actionObj.action = pa;
                  mInp.value = pm; aInp.value = pa;
                };
                frag.appendChild(mkLabeled("Control Center Preset", preSel));
                const g2 = mkEl("div", "ds-grid-2");
                g2.appendChild(mkLabeled("Module", mInp));
                g2.appendChild(mkLabeled("Action", aInp));
                frag.appendChild(g2);
              } else if (type === "ccSlider") {
                const sel = mkEl("select", "ds-select");
                for (const m of ["volume", "brightness", "kbdbrightness"]) {
                  const o = mkEl("option", "", m); o.value = m; sel.appendChild(o);
                }
                sel.value = ["volume", "brightness", "kbdbrightness"].includes(String(actionObj.module || "").toLowerCase())
                  ? String(actionObj.module).toLowerCase() : "volume";
                sel.onchange = () => { actionObj.module = sel.value; };
                frag.appendChild(mkLabeled("Slider Target", sel));
              } else if (type === "scroll") {
                const axSel = mkEl("select", "ds-select");
                for (const ax of ["vertical", "horizontal"]) {
                  const o = mkEl("option", "", ax); o.value = ax; axSel.appendChild(o);
                }
                axSel.value = actionObj.axis === "horizontal" ? "horizontal" : "vertical";
                axSel.onchange = () => { actionObj.axis = axSel.value; };
                const dInp = mkEl("input", "ds-input");
                dInp.type = "number"; dInp.value = String(actionObj.delta || 3);
                dInp.oninput = () => { actionObj.delta = parseInt(dInp.value, 10) || 1; };
                const uSel = mkEl("select", "ds-select");
                for (const u of ["line", "pixel"]) {
                  const o = mkEl("option", "", u); o.value = u; uSel.appendChild(o);
                }
                uSel.value = actionObj.units === "pixel" ? "pixel" : "line";
                uSel.onchange = () => { actionObj.units = uSel.value; };
                const g = mkEl("div", "ds-grid-2");
                g.appendChild(mkLabeled("Axis", axSel));
                g.appendChild(mkLabeled("Delta", dInp));
                frag.appendChild(g);
                frag.appendChild(mkLabeled("Units", uSel));
              } else if (type === "scrub") {
                const tInp = mkEl("input", "ds-input");
                tInp.value = actionObj.target || "timeline";
                tInp.oninput = () => { actionObj.target = tInp.value; };
                const bInp = mkEl("input", "ds-input");
                bInp.value = actionObj.stepChordBack || "left";
                bInp.oninput = () => { actionObj.stepChordBack = bInp.value; };
                const fInp = mkEl("input", "ds-input");
                fInp.value = actionObj.stepChordFwd || "right";
                fInp.oninput = () => { actionObj.stepChordFwd = fInp.value; };
                const sInp = mkEl("input", "ds-input");
                sInp.type = "number"; sInp.step = "0.25"; sInp.min = "0.25"; sInp.max = "4";
                sInp.value = String(actionObj.sensitivity ?? 1.0);
                sInp.oninput = () => { actionObj.sensitivity = Math.max(0.25, parseFloat(sInp.value) || 1.0); };
                frag.appendChild(mkLabeled("Target", tInp));
                const g = mkEl("div", "ds-grid-2");
                g.appendChild(mkLabeled("Back Chord", bInp));
                g.appendChild(mkLabeled("Fwd Chord", fInp));
                frag.appendChild(g);
                frag.appendChild(mkLabeled("Sensitivity", sInp));
              } else if (type === "mediaKey") {
                const sel = mkEl("select", "ds-select");
                for (const mk of MEDIA_KEY_ACTIONS) {
                  const o = mkEl("option", "", mk); o.value = mk; sel.appendChild(o);
                }
                sel.value = MEDIA_KEY_ACTIONS.includes(actionObj.action) ? actionObj.action : "playpause";
                sel.onchange = () => { actionObj.action = sel.value; };
                frag.appendChild(mkLabeled("Media Key", sel));
              }
              box.replaceChildren(frag);
            };
            renderInner();
            return box;
          }

          function openWidgetProperties(widgetId) {
            const found = findWidget(widgetId);
            if (!found) return;
            const { page, widget } = found;
            const draft = cloneConfig(widget);
            const body = mkEl("div", "ds-field");
            body.style.gap = "10px";

            const errEl = mkEl("div", "ds-err", "");

            const titleInp = mkEl("input", "ds-input");
            titleInp.value = draft.title || "";
            titleInp.placeholder = "Button title";
            const subInp = mkEl("input", "ds-input");
            subInp.value = draft.subtitle || "";
            subInp.placeholder = "Subtitle / legend";
            const idGrid = mkEl("div", "ds-grid-2");
            idGrid.appendChild(mkLabeled("Title", titleInp));
            idGrid.appendChild(mkLabeled("Subtitle", subInp));
            body.appendChild(idGrid);

            // Kind & Guard
            const kindSel = mkEl("select", "ds-select");
            for (const k of ["button", "toggle", "slider", "dial"]) {
              const o = mkEl("option", "", k); o.value = k; kindSel.appendChild(o);
            }
            kindSel.value = draft.kind || "button";
            const guardSel = mkEl("select", "ds-select");
            for (const g of ["none", "doubleTap", "hold"]) {
              const o = mkEl("option", "", g); o.value = g; guardSel.appendChild(o);
            }
            guardSel.value = draft.guardMode || "none";
            const kgGrid = mkEl("div", "ds-grid-2");
            kgGrid.appendChild(mkLabeled("Kind", kindSel));
            kgGrid.appendChild(mkLabeled("Guard", guardSel));
            body.appendChild(kgGrid);

            // Span segmented selector
            const spanWrap = mkEl("div", "ds-row");
            const renderSpanBtns = () => {
              const frag = document.createDocumentFragment();
              const curSlots = (widget.span ? widget.span.w * widget.span.h : 1);
              const baseSlots = pageSlots(page) - curSlots;
              for (const [sw, sh] of allowedSpansForKind(kindSel.value)) {
                const btn = mkEl("button", "deck-edit-pill" + (draft.span.w === sw && draft.span.h === sh ? " primary" : ""), `${sw}×${sh}`);
                btn.type = "button";
                btn.disabled = baseSlots + sw * sh > MAX_SLOTS_PER_PAGE;
                btn.onclick = () => { draft.span = { w: sw, h: sh }; renderSpanBtns(); };
                frag.appendChild(btn);
              }
              spanWrap.replaceChildren(frag);
            };
            renderSpanBtns();
            body.appendChild(mkLabeled("Size (Span)", spanWrap));
            kindSel.onchange = () => { draft.kind = kindSel.value; renderSpanBtns(); };

            // Accent swatches
            const swatchRow = mkEl("div", "ds-swatch-row");
            const renderSwatches = () => {
              const frag = document.createDocumentFragment();
              for (const name of EDITOR_SWATCHES) {
                const sw = mkEl("button", "ds-swatch" + (draft.accent === name || (name === "neutral" && draft.accent === "slate") ? " active" : ""));
                sw.type = "button";
                sw.title = name;
                sw.style.background = ACCENTS[name] || "#a8a298";
                sw.onclick = () => { draft.accent = name === "neutral" ? "slate" : name; renderSwatches(); };
                frag.appendChild(sw);
              }
              swatchRow.replaceChildren(frag);
            };
            renderSwatches();
            body.appendChild(mkLabeled("Accent", swatchRow));

            // Icon picker + custom emoji
            const iconCustom = mkEl("input", "ds-input");
            iconCustom.value = draft.icon || "";
            iconCustom.placeholder = "Icon key or custom emoji";
            const iconGrid = mkEl("div", "ds-icon-grid");
            const renderIcons = () => {
              const frag = document.createDocumentFragment();
              for (const key of Object.keys(ICONS)) {
                const ib = mkEl("button", "ds-icon-btn" + (draft.icon === key ? " active" : ""));
                ib.type = "button"; ib.title = key;
                ib.appendChild(deckIcon(key));
                ib.onclick = () => { draft.icon = key; iconCustom.value = key; renderIcons(); };
                frag.appendChild(ib);
              }
              iconGrid.replaceChildren(frag);
            };
            iconCustom.oninput = () => { draft.icon = iconCustom.value.trim() || "command"; renderIcons(); };
            renderIcons();
            body.appendChild(mkLabeled("Icon", iconCustom));
            body.appendChild(iconGrid);

            // Action type editor
            const actTypeSel = mkEl("select", "ds-select");
            for (const t of ALL_ACTION_TYPES) {
              const o = mkEl("option", "", t); o.value = t; actTypeSel.appendChild(o);
            }
            actTypeSel.value = draft.action && ALL_ACTION_TYPES.includes(draft.action.type) ? draft.action.type : "hotkey";
            const actHolder = mkEl("div", "ds-field");
            const renderActEditor = () => {
              actHolder.replaceChildren(buildActionEditor(draft.action, true, () => { errEl.textContent = ""; }));
            };
            actTypeSel.onchange = () => {
              draft.action = defaultActionForType(actTypeSel.value);
              errEl.textContent = "";
              renderActEditor();
            };
            body.appendChild(mkLabeled("Action Type", actTypeSel));
            renderActEditor();
            body.appendChild(actHolder);
            body.appendChild(errEl);

            // Footer buttons
            const actions = mkEl("div", "ds-actions");
            const testBtn = mkEl("button", "", "Test Run"); testBtn.type = "button";
            testBtn.onclick = () => {
              const aErr = validateActionClient(draft.action, 0);
              if (aErr) { errEl.textContent = aErr; return; }
              const reqId = `dt-${Date.now()}-${++reqSeq}`;
              send({ type: "deck_action", reqId, inlineAction: draft.action, phase: "tap" });
              showToast(`Testing ${titleInp.value || "widget"}…`, "preview", 1800);
            };
            const dupeBtn = mkEl("button", "", "Duplicate"); dupeBtn.type = "button";
            dupeBtn.onclick = () => { closeSheet(); duplicateWidget(widgetId); };
            const delBtn = mkEl("button", "danger", "Delete"); delBtn.type = "button";
            delBtn.onclick = () => { closeSheet(); deleteWidget(widgetId); };
            const saveBtn = mkEl("button", "primary", "Save Widget"); saveBtn.type = "button";
            saveBtn.onclick = () => {
              const title = titleInp.value.trim();
              if (!title) { errEl.textContent = "Title cannot be empty."; return; }
              const aErr = validateActionClient(draft.action, 0);
              if (aErr) { errEl.textContent = aErr; return; }
              const curSlots = (widget.span ? widget.span.w * widget.span.h : 1);
              const nextSlots = draft.span.w * draft.span.h;
              if (pageSlots(page) - curSlots + nextSlots > MAX_SLOTS_PER_PAGE) {
                errEl.textContent = `Page exceeds ${MAX_SLOTS_PER_PAGE} slot limit.`; return;
              }
              pushUndo();
              widget.title = title;
              const sub = subInp.value.trim();
              if (sub) widget.subtitle = sub; else delete widget.subtitle;
              widget.icon = draft.icon || "command";
              widget.accent = draft.accent || "coral";
              widget.kind = kindSel.value;
              widget.guardMode = guardSel.value;
              widget.span = { w: draft.span.w, h: draft.span.h };
              widget.action = draft.action;
              widget.updatedAt = new Date().toISOString();
              closeSheet();
              renderAll();
              updateEditChrome();
              scheduleSave(false);
              showToast(`Saved ${widget.title}`, "edit", 5000, { label: "Undo", onClick: () => undoLast(true) });
            };
            actions.appendChild(testBtn);
            actions.appendChild(dupeBtn);
            actions.appendChild(delBtn);
            actions.appendChild(saveBtn);
            body.appendChild(actions);

            openSheet("props", `Edit: ${widget.title}`, body);
          }

          function addWidgetToActivePage(spec) {
            const page = getActivePage();
            if (!page) return;
            const need = (spec.span.w || 1) * (spec.span.h || 1);
            if (page.widgets.length >= MAX_WIDGETS_PER_PAGE || pageSlots(page) + need > MAX_SLOTS_PER_PAGE) {
              showToast("Page full — add a new page first", "limit", 2800);
              return;
            }
            pushUndo();
            const w = {
              id: uid("w"),
              pageId: page.id,
              title: spec.title,
              subtitle: spec.subtitle,
              icon: spec.icon || "command",
              accent: spec.accent || "coral",
              kind: spec.kind || "button",
              span: { w: spec.span.w || 1, h: spec.span.h || 1 },
              order: page.widgets.length,
              guardMode: spec.guardMode || "none",
              action: spec.action,
              updatedAt: new Date().toISOString(),
            };
            page.widgets.push(w);
            normalizePageOrders(page);
            selectedWidgetId = w.id;
            closeSheet();
            renderAll();
            updateEditChrome();
            scheduleSave(false);
            showToast(`Added ${w.title}`, "edit", 5000, { label: "Undo", onClick: () => undoLast(true) });
            openWidgetProperties(w.id);
          }

          function openAddWidgetSheet(initialTab = "hotkey") {
            const body = mkEl("div", "ds-field");
            body.style.gap = "10px";
            let tab = initialTab;
            const tabsBar = mkEl("div", "ds-tabs");
            const content = mkEl("div", "ds-field");
            content.style.gap = "8px";

            const tabDefs = [
              ["hotkey", "Hotkey"],
              ["slider", "Slider/Dial"],
              ["macro", "Macro/SC"],
              ["page", "Page/Preset"],
            ];

            const renderContent = () => {
              const page = getActivePage();
              const used = page ? pageSlots(page) : 0;
              const rem = MAX_SLOTS_PER_PAGE - used;
              const frag = document.createDocumentFragment();

              if (tab === "page") {
                const prof = getActiveProfile();
                const pages = getPages();
                frag.appendChild(mkEl("div", "ds-note", `Pages: ${pages.length}/${MAX_PAGES} · Active slots: ${used}/${MAX_SLOTS_PER_PAGE}`));

                const newTitle = mkEl("input", "ds-input");
                newTitle.placeholder = "New page title (e.g. Calls)";
                const addPageBtn = mkEl("button", "deck-edit-pill primary", "+ Add Page");
                addPageBtn.type = "button";
                addPageBtn.disabled = pages.length >= MAX_PAGES;
                addPageBtn.onclick = () => {
                  if (!prof || pages.length >= MAX_PAGES) return;
                  const t = newTitle.value.trim() || `Page ${pages.length + 1}`;
                  pushUndo();
                  const np = { id: uid("page"), title: t, icon: "grid", columns: 4, reflow: "dense", widgets: [] };
                  prof.pages.push(np);
                  activePageId = np.id;
                  closeSheet();
                  renderAll();
                  updateEditChrome();
                  scheduleSave(false);
                  showToast(`Added page ${t}`, "page", 2400);
                };
                const addRow = mkEl("div", "ds-row");
                newTitle.style.flex = "1";
                addRow.appendChild(newTitle);
                addRow.appendChild(addPageBtn);
                frag.appendChild(mkLabeled("Create Page", addRow));

                if (page) {
                  const renInp = mkEl("input", "ds-input");
                  renInp.value = page.title;
                  renInp.style.flex = "1";
                  const renBtn = mkEl("button", "deck-edit-pill", "Rename");
                  renBtn.type = "button";
                  renBtn.onclick = () => {
                    const t = renInp.value.trim();
                    if (!t) return;
                    pushUndo();
                    page.title = t;
                    renderAll();
                    updateEditChrome();
                    scheduleSave(false);
                    showToast(`Renamed to ${t}`, "page", 1800);
                  };
                  const renRow = mkEl("div", "ds-row");
                  renRow.appendChild(renInp); renRow.appendChild(renBtn);
                  frag.appendChild(mkLabeled("Rename Active Page", renRow));

                  const delPageBtn = mkEl("button", "deck-edit-pill danger", `Delete Page "${page.title}"`);
                  delPageBtn.type = "button";
                  delPageBtn.disabled = pages.length <= 1;
                  delPageBtn.onclick = () => {
                    if (!prof || prof.pages.length <= 1) return;
                    pushUndo();
                    prof.pages = prof.pages.filter((p) => p.id !== page.id);
                    activePageId = prof.pages[0].id;
                    selectedWidgetId = null;
                    closeSheet();
                    renderAll();
                    updateEditChrome();
                    scheduleSave(false);
                    showToast(`Deleted page ${page.title}`, "page", 5000, { label: "Undo", onClick: () => undoLast(true) });
                  };
                  frag.appendChild(delPageBtn);
                }
                const resetBtn = mkEl("button", "deck-edit-pill danger", "Reset Presets…");
                resetBtn.type = "button";
                resetBtn.onclick = () => openResetSheet();
                frag.appendChild(resetBtn);
                content.replaceChildren(frag);
                return;
              }

              if (rem <= 0 || (page && page.widgets.length >= MAX_WIDGETS_PER_PAGE)) {
                const msg = mkEl("div", "ds-note", `Active page is full (${used}/${MAX_SLOTS_PER_PAGE} slots). Delete or shrink a tile, or add a new page.`);
                frag.appendChild(msg);
                const jump = mkEl("button", "deck-edit-pill primary", "Add New Page");
                jump.type = "button";
                jump.onclick = () => { tab = "page"; renderTabs(); renderContent(); };
                frag.appendChild(jump);
                content.replaceChildren(frag);
                return;
              }

              frag.appendChild(mkEl("div", "ds-note", `${rem} slot${rem === 1 ? "" : "s"} free on "${page ? page.title : ""}"`));
              const list = mkEl("div", "ds-preset-list");
              let presets = [];
              if (tab === "hotkey") {
                presets = [
                  { title: "Hotkey", subtitle: "⌘K", icon: "command", accent: "coral", kind: "button", span: { w: 1, h: 1 }, action: { type: "hotkey", chord: "cmd+k" } },
                  { title: "Toggle Key", subtitle: "Mute", icon: "mute", accent: "mint", kind: "toggle", span: { w: 1, h: 1 }, action: { type: "ccAction", module: "mute", action: "toggle" } },
                  { title: "Paste Text", subtitle: "Snippet", icon: "comment", accent: "amber", kind: "button", span: { w: 1, h: 1 }, action: { type: "textPaste", text: "Hello", mode: "paste" } },
                  { title: "Window Tile", subtitle: "Left", icon: "win-left", accent: "cyan", kind: "button", span: { w: 1, h: 1 }, action: { type: "windowTile", layout: "left" } },
                  { title: "Launch App", subtitle: "App", icon: "terminal", accent: "violet", kind: "button", span: { w: 1, h: 1 }, action: { type: "appLaunch", name: "Terminal", bundleId: "com.apple.Terminal", focusOnly: false } },
                ];
              } else if (tab === "slider") {
                presets = [
                  { title: "Volume", subtitle: "Slider", icon: "volume", accent: "cyan", kind: "slider", span: { w: 2, h: 1 }, action: { type: "ccSlider", module: "volume", min: 0, max: 1, step: 0.02, throttleMs: 55 } },
                  { title: "Brightness", subtitle: "Slider", icon: "sun", accent: "amber", kind: "slider", span: { w: 2, h: 1 }, action: { type: "ccSlider", module: "brightness", min: 0, max: 1, step: 0.02, throttleMs: 55 } },
                  { title: "Scroll Dial", subtitle: "Dial", icon: "dial", accent: "coral", kind: "dial", span: { w: 1, h: 1 }, action: { type: "scroll", axis: "vertical", delta: 3, units: "line" } },
                  { title: "Scrub Wheel", subtitle: "2×1", icon: "dial", accent: "violet", kind: "dial", span: { w: 2, h: 1 }, action: { type: "scrub", target: "timeline", stepChordBack: "left", stepChordFwd: "right", sensitivity: 1.0 } },
                ];
              } else if (tab === "macro") {
                presets = [
                  { title: "Macro", subtitle: "Steps", icon: "workflow", accent: "orange", kind: "button", span: { w: 2, h: 1 }, action: { type: "macro", steps: [{ action: { type: "hotkey", chord: "cmd+s" }, delayMs: 80 }], continueOnError: false } },
                  { title: "Shortcut", subtitle: "Apple", icon: "command", accent: "coral", kind: "button", span: { w: 1, h: 1 }, action: { type: "shortcut", name: shortcutNames[0] || "Glide Focus" } },
                  { title: "Workflow", subtitle: "Glide", icon: "workflow", accent: "indigo", kind: "button", span: { w: 2, h: 1 }, action: { type: "workflow", workflowId: "split focus" } },
                  { title: "Open URL", subtitle: "Link", icon: "search", accent: "cyan", kind: "button", span: { w: 1, h: 1 }, action: { type: "url", url: "https://example.com" } },
                ];
              }
              for (const spec of presets) {
                const need = spec.span.w * spec.span.h;
                const btn = mkEl("button", "ds-preset-btn");
                btn.type = "button";
                btn.disabled = need > rem;
                const left = mkEl("span", "", `${spec.title} (${spec.span.w}×${spec.span.h})`);
                const right = mkEl("span", "cc-src-badge", spec.action.type);
                btn.appendChild(left); btn.appendChild(right);
                btn.onclick = () => addWidgetToActivePage(spec);
                list.appendChild(btn);
              }
              frag.appendChild(list);
              content.replaceChildren(frag);
            };

            const renderTabs = () => {
              const frag = document.createDocumentFragment();
              for (const [id, lbl] of tabDefs) {
                const b = mkEl("button", tab === id ? "active" : "", lbl);
                b.type = "button";
                b.onclick = () => { tab = id; renderTabs(); renderContent(); };
                frag.appendChild(b);
              }
              tabsBar.replaceChildren(frag);
            };
            renderTabs();
            renderContent();
            body.appendChild(tabsBar);
            body.appendChild(content);
            openSheet("add", "Add Widget / Page", body);
          }

          function openResetSheet() {
            const page = getActivePage();
            const isPresetPage = page && PRESET_IDS.includes(page.id);
            const body = mkEl("div", "ds-field");
            body.style.gap = "10px";
            body.appendChild(mkEl("div", "ds-note", "Resetting restores built-in starter controls from your Mac. You can undo locally right after."));

            const list = mkEl("div", "ds-preset-list");
            const doReset = (presetId, label) => {
              pushUndo();
              closeSheet();
              setSyncBadge("syncing", "Syncing…");
              const reqId = `dr-${Date.now()}-${++reqSeq}`;
              send({ type: "deck_reset_presets", reqId, presetId, confirm: true });
              showToast(`Resetting ${label}…`, "preset", 5000, { label: "Undo", onClick: () => undoLast(true) });
            };
            if (isPresetPage) {
              const b1 = mkEl("button", "ds-preset-btn"); b1.type = "button";
              b1.appendChild(mkEl("span", "", `Reset "${page.title}" preset`));
              b1.appendChild(mkEl("span", "cc-src-badge", page.id));
              b1.onclick = () => doReset(page.id, page.title);
              list.appendChild(b1);
            }
            const bAll = mkEl("button", "ds-preset-btn"); bAll.type = "button";
            bAll.style.borderColor = "rgba(239,68,68,0.45)";
            bAll.appendChild(mkEl("span", "", "Reset All Built-In Presets"));
            bAll.appendChild(mkEl("span", "cc-src-badge", "all"));
            bAll.onclick = () => doReset("all", "all presets");
            list.appendChild(bAll);
            body.appendChild(list);

            const cancel = mkEl("button", "deck-edit-pill", "Cancel"); cancel.type = "button";
            cancel.onclick = () => closeSheet();
            body.appendChild(cancel);
            openSheet("reset", "Reset Deck Presets", body);
          }

          function openConflictSheet(conflictInfo) {
            pendingConflict = conflictInfo;
            setSyncBadge("conflict", "Conflict!");
            const body = mkEl("div", "ds-field");
            body.style.gap = "10px";
            body.appendChild(mkEl("div", "ds-note", `Your Mac updated deck.json (rev ${conflictInfo.serverRevision}) while you were editing (rev ${revision}). Choose which version to keep.`));
            const acts = mkEl("div", "ds-actions");
            const reloadBtn = mkEl("button", "", "Reload Mac"); reloadBtn.type = "button";
            reloadBtn.onclick = () => {
              const st = pendingConflict && pendingConflict.serverState;
              pendingConflict = null;
              if (st && st.config) {
                config = st.config;
                revision = Number(st.revision || config.revision || 0);
                etag = String(st.etag || "");
                saveCache();
                setSyncBadge("synced", "Synced");
                renderAll();
                updateEditChrome();
                showToast("Loaded Mac deck", "synced", 2200);
              } else {
                requestState();
              }
              closeSheet();
            };
            const overwriteBtn = mkEl("button", "primary", "Keep Mine (Overwrite)"); overwriteBtn.type = "button";
            overwriteBtn.onclick = () => {
              const srvRev = pendingConflict ? pendingConflict.serverRevision : revision;
              pendingConflict = null;
              revision = Number(srvRev || revision);
              closeSheet();
              scheduleSave(true);
            };
            acts.appendChild(reloadBtn);
            acts.appendChild(overwriteBtn);
            body.appendChild(acts);
            openSheet("conflict", "Sync Conflict (409)", body);
          }

          function updateEditChrome() {
            document.body.classList.toggle("deck-editing", editMode && tier === "deck");
            const bar = $("deck-edit-bar");
            const selBar = $("deck-sel-bar");
            const editBtn = $("deck-edit-btn");
            if (editBtn) editBtn.classList.toggle("on", editMode);
            if (!bar || !selBar) return;
            const showBar = editMode && tier === "deck";
            bar.classList.toggle("hidden", !showBar);
            const page = getActivePage();
            const lbl = $("deck-edit-label");
            if (lbl) lbl.textContent = page ? `Editing: ${page.title} (${pageSlots(page)}/${MAX_SLOTS_PER_PAGE})` : "Editing";
            const undoBtn = $("deck-undo-btn");
            if (undoBtn) {
              undoBtn.disabled = undoStack.length === 0;
              undoBtn.textContent = undoStack.length ? `Undo (${undoStack.length})` : "Undo";
            }
            if (!showBar || !selectedWidgetId) {
              selBar.classList.add("hidden");
              selBar.replaceChildren();
              return;
            }
            const found = findWidget(selectedWidgetId);
            if (!found) {
              selectedWidgetId = null;
              selBar.classList.add("hidden");
              return;
            }
            const { page: pg, widget: w } = found;
            const frag = document.createDocumentFragment();
            frag.appendChild(mkEl("span", "deck-sel-title", w.title));
            const mkAct = (txt, cls, fn) => {
              const b = mkEl("button", `deck-edit-pill ${cls || ""}`.trim(), txt);
              b.type = "button"; b.onclick = fn; return b;
            };
            frag.appendChild(mkAct("Edit", "primary", () => openWidgetProperties(w.id)));
            frag.appendChild(mkAct(swapSourceId === w.id ? "Cancel Swap" : "Swap", "", () => {
              if (swapSourceId === w.id) { swapSourceId = null; }
              else { swapSourceId = w.id; showToast("Tap another tile to swap", "swap", 2000); }
              renderGrid(); updateEditChrome();
            }));
            frag.appendChild(mkAct("Dupe", "", () => duplicateWidget(w.id)));
            frag.appendChild(mkAct("Del", "danger", () => deleteWidget(w.id)));

            const spanSeg = mkEl("div", "deck-span-seg");
            const baseSlots = pageSlots(pg) - ((w.span && w.span.w) || 1) * ((w.span && w.span.h) || 1);
            for (const [sw, sh] of allowedSpansForKind(w.kind)) {
              const active = (w.span && w.span.w === sw && w.span.h === sh);
              const sb = mkEl("button", active ? "active" : "", `${sw}×${sh}`);
              sb.type = "button";
              sb.disabled = baseSlots + sw * sh > MAX_SLOTS_PER_PAGE;
              sb.onclick = () => resizeWidget(w.id, sw, sh);
              spanSeg.appendChild(sb);
            }
            frag.appendChild(spanSeg);
            selBar.replaceChildren(frag);
            selBar.classList.remove("hidden");
          }

          function setEditMode(next) {
            if (next && docked) {
              showToast("Exit docked mode to edit", "deck", 1600);
              return;
            }
            const want = !!next && tier === "deck";
            if (want === editMode) return;
            editMode = want;
            selectedWidgetId = null;
            swapSourceId = null;
            if (editMode) {
              history.pushState({ glideDrawer: "deckEdit" }, "");
            } else {
              closeSheet();
            }
            renderAll();
            updateEditChrome();
          }

          function getActiveProfile() {
            if (!config || !Array.isArray(config.profiles) || !config.profiles.length) return null;
            return config.profiles.find((p) => p.id === config.activeProfileId) || config.profiles[0];
          }

          function getPages() {
            const prof = getActiveProfile();
            return prof && Array.isArray(prof.pages) ? prof.pages : [];
          }

          function getActivePage() {
            const pages = getPages();
            if (!pages.length) return null;
            const found = pages.find((p) => p.id === activePageId);
            if (found) return found;
            activePageId = pages[0].id;
            return pages[0];
          }

          function totalWidgetCount() {
            let n = 0;
            for (const p of getPages()) if (Array.isArray(p.widgets)) n += p.widgets.length;
            return n;
          }

          function legendForAction(w) {
            if (w.subtitle) return w.subtitle;
            const a = w.action || {};
            if (a.type === "hotkey" && a.chord) return a.chord;
            if (a.type === "windowTile" && a.layout) return a.layout;
            if (a.type === "mediaKey" && a.action) return a.action;
            return "";
          }

          function sliderTargetForAction(a) {
            if (!a) return null;
            if (a.type === "ccSlider") {
              const m = String(a.module || "").toLowerCase();
              if (m === "volume") return "volume";
              if (m === "brightness") return "brightness";
              if (m === "kbdbrightness") return "kbdBrightness";
            }
            if (a.type === "scroll") {
              return String(a.axis || "").toLowerCase() === "horizontal" ? "scrollX" : "scrollY";
            }
            if (a.type === "scrub") return "scrub";
            return null;
          }

          function readToggleFromTelemetry(w) {
            const a = w.action || {};
            if (a.type === "mediaKey" && String(a.action || "").toLowerCase() === "mic_mute") {
              return typeof micMuted === "boolean" ? micMuted : null;
            }
            if (a.type === "ccAction") {
              const mod = String(a.module || "").toLowerCase();
              const cc = lastCCState && lastCCState.modules;
              if (mod === "mute" && cc && cc.sound) return !!cc.sound.muted;
              if (mod === "appearance" && cc && cc.appearance) return !!cc.appearance.dark;
              if (mod === "stagemanager" && cc && cc.appearance) return !!cc.appearance.stageManager;
              if (mod === "keepawake") return !!keepAwake;
            }
            return null;
          }

          function readSliderFromTelemetry(target) {
            const cc = lastCCState && lastCCState.modules;
            if (!cc) return null;
            if (target === "volume" && cc.sound && typeof cc.sound.volume === "number") return cc.sound.volume;
            if (target === "brightness" && cc.brightness && typeof cc.brightness.value === "number") return cc.brightness.value;
            if (target === "kbdBrightness" && cc.kbdBrightness && typeof cc.kbdBrightness.value === "number") return cc.kbdBrightness.value;
            return null;
          }

          function applyToggleDOM(widgetId) {
            const el = widgetEls.get(widgetId);
            if (!el) return;
            const on = !!toggleState[widgetId];
            el.classList.toggle("is-on", on);
            el.setAttribute("aria-pressed", on ? "true" : "false");
          }

          function applySliderDOM(widgetId, val, isVert) {
            const el = widgetEls.get(widgetId);
            if (!el) return;
            const fill = el.querySelector(".deck-slider-fill");
            const valEl = el.querySelector(".deck-slider-val");
            if (val === null || val === undefined || !Number.isFinite(val)) {
              if (valEl) valEl.textContent = "—%";
              if (fill) fill.style[isVert ? "height" : "width"] = "0%";
              return;
            }
            const clamped = Math.max(0, Math.min(1, val));
            const pct = Math.round(clamped * 100);
            if (fill) fill.style[isVert ? "height" : "width"] = `${pct}%`;
            if (valEl) valEl.textContent = `${pct}%`;
            el.setAttribute("aria-valuenow", String(pct));
          }

          function applyDialArcDOM(widgetId, angleDeg) {
            const el = widgetEls.get(widgetId);
            if (!el) return;
            const arc = el.querySelector(".deck-dial-arc");
            const knob = el.querySelector(".deck-dial-knob");
            const norm = (((angleDeg % 360) + 360) % 360) / 360;
            if (arc) {
              const r = 18;
              const circ = 2 * Math.PI * r;
              arc.setAttribute("stroke-dasharray", `${(circ * Math.max(0.06, norm)).toFixed(1)} ${circ.toFixed(1)}`);
            }
            if (knob) {
              const rad = (angleDeg - 90) * (Math.PI / 180);
              knob.setAttribute("cx", (24 + Math.cos(rad) * 18).toFixed(1));
              knob.setAttribute("cy", (24 + Math.sin(rad) * 18).toFixed(1));
            }
          }

          function sendDeckAction(widget, slot = "tap", confirmed = false, phase = "tap") {
            const reqId = `da-${Date.now()}-${++reqSeq}`;
            const el = widgetEls.get(widget.id);
            let prevToggle = undefined;
            if (widget.kind === "toggle" && slot === "tap") {
              prevToggle = !!toggleState[widget.id];
              toggleState[widget.id] = !prevToggle;
              toggleSuppressUntil[widget.id] = Date.now() + ECHO_SUPPRESS_MS;
              applyToggleDOM(widget.id);
              if (el) el.classList.add("is-pending");
            }
            const runTimer = setTimeout(() => {
              const cur = widgetEls.get(widget.id);
              if (cur && pendingActions.has(reqId)) cur.classList.add("is-running");
            }, RUNNING_DELAY_MS);
            let rollbackTimer = null;
            if (widget.kind === "toggle" && prevToggle !== undefined) {
              rollbackTimer = setTimeout(() => {
                if (!pendingActions.has(reqId)) return;
                pendingActions.delete(reqId);
                clearTimeout(runTimer);
                toggleState[widget.id] = prevToggle;
                applyToggleDOM(widget.id);
                const cur = widgetEls.get(widget.id);
                if (cur) cur.classList.remove("is-running", "is-pending");
                haptic([30, 40, 30]);
                showToast(`${widget.title} timed out`, "error", 2200);
              }, TOGGLE_ROLLBACK_MS);
            }
            pendingActions.set(reqId, { widgetId: widget.id, slot, confirmed, runTimer, rollbackTimer, prevToggle, title: widget.title });
            send({ type: "deck_action", reqId, widgetId: widget.id, slot, phase, confirmed });
          }

          function clearArm(widgetId) {
            const t = armedWidgets.get(widgetId);
            if (t) { clearTimeout(t); armedWidgets.delete(widgetId); }
            const el = widgetEls.get(widgetId);
            if (el) {
              el.classList.remove("is-armed");
              const leg = el.querySelector(".deck-legend");
              if (leg && el.dataset.origLegend !== undefined) leg.textContent = el.dataset.origLegend;
            }
          }

          function flashError(widgetId, badgeText = "") {
            const el = widgetEls.get(widgetId);
            if (!el) return;
            el.classList.remove("is-error");
            void el.offsetWidth;
            el.classList.add("is-error");
            let badge = el.querySelector(".deck-step-badge");
            if (badgeText) {
              if (!badge) {
                badge = document.createElement("span");
                badge.className = "deck-step-badge";
                const slot = el.querySelector(".deck-status-slot");
                if (slot) slot.appendChild(badge);
              }
              badge.textContent = badgeText;
            }
            setTimeout(() => {
              el.classList.remove("is-error");
              if (badge && badgeText) setTimeout(() => { if (badge.parentNode) badge.remove(); }, 2200);
            }, 260);
          }

          function buildHoldRingSVG() {
            const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
            svg.setAttribute("viewBox", "0 0 24 24");
            svg.setAttribute("class", "deck-hold-ring");
            const bg = document.createElementNS("http://www.w3.org/2000/svg", "circle");
            bg.setAttribute("cx", "12"); bg.setAttribute("cy", "12"); bg.setAttribute("r", "9");
            bg.setAttribute("fill", "none"); bg.setAttribute("stroke", "rgba(247,245,239,0.22)"); bg.setAttribute("stroke-width", "3");
            const fg = document.createElementNS("http://www.w3.org/2000/svg", "circle");
            fg.setAttribute("cx", "12"); fg.setAttribute("cy", "12"); fg.setAttribute("r", "9");
            fg.setAttribute("fill", "none"); fg.setAttribute("stroke", "#fbbf24"); fg.setAttribute("stroke-width", "3");
            fg.setAttribute("stroke-dasharray", "0 56.55");
            fg.setAttribute("transform", "rotate(-90 12 12)");
            fg.setAttribute("class", "deck-hold-progress");
            svg.appendChild(bg); svg.appendChild(fg);
            return svg;
          }

          function bindButtonOrToggle(tile, cap, w) {
            const guard = w.guardMode || "none";
            let lpTimer = null, holdRAF = null, holdStart = 0, downX = 0, downY = 0, fired = false, cancelled = false;
            const ring = guard === "hold" ? buildHoldRingSVG() : null;
            if (ring) cap.appendChild(ring);

            const stopHoldAnim = () => {
              if (holdRAF) { cancelAnimationFrame(holdRAF); holdRAF = null; }
              tile.classList.remove("is-holding");
              if (ring) {
                const fg = ring.querySelector(".deck-hold-progress");
                if (fg) fg.setAttribute("stroke-dasharray", "0 56.55");
              }
            };

            const cleanup = () => {
              tile.classList.remove("is-pressed");
              if (lpTimer) { clearTimeout(lpTimer); lpTimer = null; }
              stopHoldAnim();
            };

            cap.addEventListener("pointerdown", (e) => {
              if (e.button && e.button !== 0) return;
              recordUserActivity();
              fired = false; cancelled = false; downX = e.clientX; downY = e.clientY;
              try { cap.setPointerCapture(e.pointerId); } catch {}
              tile.classList.add("is-pressed");
              haptic(w.kind === "toggle" ? 12 : 8);

              if (guard === "hold") {
                holdStart = performance.now();
                tile.classList.add("is-holding");
                const step = () => {
                  if (cancelled || fired) return;
                  const frac = Math.min(1, (performance.now() - holdStart) / HOLD_GUARD_MS);
                  if (ring) {
                    const fg = ring.querySelector(".deck-hold-progress");
                    if (fg) fg.setAttribute("stroke-dasharray", `${(frac * 56.55).toFixed(2)} 56.55`);
                  }
                  if (frac >= 1) {
                    fired = true;
                    stopHoldAnim();
                    haptic([18, 30, 18]);
                    sendDeckAction(w, "tap", true);
                    return;
                  }
                  holdRAF = requestAnimationFrame(step);
                };
                holdRAF = requestAnimationFrame(step);
              } else if (w.longPressAction) {
                lpTimer = setTimeout(() => {
                  lpTimer = null;
                  if (cancelled) return;
                  fired = true;
                  haptic([10, 25, 14]);
                  sendDeckAction(w, "longPress", false);
                }, LONG_PRESS_MS);
              }
            });

            cap.addEventListener("pointermove", (e) => {
              if (Math.abs(e.clientX - downX) > 10 || Math.abs(e.clientY - downY) > 10) {
                cancelled = true;
                cleanup();
              }
            });

            cap.addEventListener("pointercancel", () => {
              cancelled = true;
              cleanup();
            });

            cap.addEventListener("pointerup", () => {
              cleanup();
              if (fired || cancelled) return;
              if (guard === "hold") return; // released early -> cancel
              if (guard === "doubleTap") {
                if (armedWidgets.has(w.id)) {
                  clearArm(w.id);
                  haptic([18, 30, 18]);
                  sendDeckAction(w, "tap", true);
                } else {
                  const leg = tile.querySelector(".deck-legend");
                  if (leg) leg.textContent = "Tap again";
                  tile.classList.add("is-armed");
                  haptic(12);
                  const t = setTimeout(() => clearArm(w.id), DOUBLE_TAP_MS);
                  armedWidgets.set(w.id, t);
                }
                return;
              }
              sendDeckAction(w, "tap", false);
            });
          }

          function bindSlider(tile, cap, w) {
            const target = sliderTargetForAction(w.action) || "volume";
            const isVert = (w.span && w.span.h > w.span.w);
            const track = cap.querySelector(".deck-slider-track");
            let dragging = false, axisLocked = false, aborted = false;
            let startX = 0, startY = 0, lastDetent = -1, lastSentVal = null;

            const readValFromPointer = (e) => {
              const r = track.getBoundingClientRect();
              if (isVert) {
                return Math.max(0, Math.min(1, 1 - (e.clientY - r.top) / Math.max(1, r.height)));
              }
              return Math.max(0, Math.min(1, (e.clientX - r.left) / Math.max(1, r.width)));
            };

            const emitSlider = (val, isFinal) => {
              const rounded = Number(val.toFixed(3));
              sliderSuppressUntil[w.id] = Date.now() + ECHO_SUPPRESS_MS;
              lastSentVal = rounded;
              send({ type: "deck_slider", reqId: isFinal ? `ds-${Date.now()}-${++reqSeq}` : undefined, widgetId: w.id, target, value: rounded, final: !!isFinal });
            };

            const updateVal = (val) => {
              sliderValues[w.id] = val;
              applySliderDOM(w.id, val, isVert);
              const detent = Math.floor(val * 10);
              if (detent !== lastDetent) {
                if (lastDetent !== -1) detentHaptic();
                lastDetent = detent;
              }
              if (!sliderTimers[w.id]) {
                sliderTimers[w.id] = setTimeout(() => {
                  sliderTimers[w.id] = null;
                  if (sliderValues[w.id] !== undefined) emitSlider(sliderValues[w.id], false);
                }, SLIDER_THROTTLE_MS);
              }
            };

            const finish = (e) => {
              if (!dragging) return;
              dragging = false; axisLocked = false;
              tile.classList.remove("is-pressed");
              if (sliderTimers[w.id]) { clearTimeout(sliderTimers[w.id]); sliderTimers[w.id] = null; }
              if (!aborted) {
                const finalVal = (e && e.clientX !== undefined) ? readValFromPointer(e) : (sliderValues[w.id] ?? lastSentVal ?? 0);
                sliderValues[w.id] = finalVal;
                applySliderDOM(w.id, finalVal, isVert);
                emitSlider(finalVal, true);
              }
            };

            cap.addEventListener("pointerdown", (e) => {
              if (e.button && e.button !== 0) return;
              recordUserActivity();
              dragging = true; axisLocked = false; aborted = false;
              startX = e.clientX; startY = e.clientY;
              lastDetent = sliderValues[w.id] !== undefined ? Math.floor(sliderValues[w.id] * 10) : -1;
              try { cap.setPointerCapture(e.pointerId); } catch {}
              tile.classList.add("is-pressed");
              const v = readValFromPointer(e);
              updateVal(v);
            });

            cap.addEventListener("pointermove", (e) => {
              if (!dragging) return;
              const dx = Math.abs(e.clientX - startX);
              const dy = Math.abs(e.clientY - startY);
              if (!axisLocked) {
                const main = isVert ? dy : dx;
                const cross = isVert ? dx : dy;
                if (cross > 8 && cross > main) {
                  aborted = true;
                  dragging = false;
                  tile.classList.remove("is-pressed");
                  if (sliderTimers[w.id]) { clearTimeout(sliderTimers[w.id]); sliderTimers[w.id] = null; }
                  try { cap.releasePointerCapture(e.pointerId); } catch {}
                  return;
                }
                if (main > 4) axisLocked = true;
              }
              updateVal(readValFromPointer(e));
            });

            cap.addEventListener("pointerup", finish);
            cap.addEventListener("pointercancel", finish);
          }

          function bindDial(tile, cap, w) {
            const target = sliderTargetForAction(w.action) || "scrollY";
            const sens = (w.action && typeof w.action.sensitivity === "number") ? w.action.sensitivity : 1.0;
            let active = false, startX = 0, startY = 0, lastY = 0, lastT = 0, totalDist = 0, startT = 0;
            let accum = 0, pendingDelta = 0, angle = dialAngles[w.id] || 0;

            const flushDial = (isFinal) => {
              const step = pendingDelta;
              pendingDelta = 0;
              if (step === 0 && !isFinal) return;
              sliderSuppressUntil[w.id] = Date.now() + ECHO_SUPPRESS_MS;
              send({
                type: "deck_slider",
                reqId: isFinal ? `dd-${Date.now()}-${++reqSeq}` : undefined,
                widgetId: w.id,
                target,
                delta: step,
                final: !!isFinal,
              });
            };

            cap.addEventListener("pointerdown", (e) => {
              if (e.button && e.button !== 0) return;
              recordUserActivity();
              active = true;
              startX = e.clientX; startY = e.clientY; lastY = e.clientY;
              startT = performance.now(); lastT = startT;
              totalDist = 0; accum = 0; pendingDelta = 0;
              try { cap.setPointerCapture(e.pointerId); } catch {}
              tile.classList.add("is-pressed");
              haptic(8);
            });

            cap.addEventListener("pointermove", (e) => {
              if (!active) return;
              const now = performance.now();
              const dy = lastY - e.clientY; // drag up = positive
              const dxFromStart = Math.abs(e.clientX - startX);
              const dt = Math.max(8, now - lastT);
              totalDist = Math.hypot(e.clientX - startX, e.clientY - startY);
              lastY = e.clientY; lastT = now;

              const fine = dxFromStart > 45;
              tile.classList.toggle("is-fine", fine);
              const speedPxPerMs = Math.abs(dy) / dt;
              const velBoost = fine ? 0.25 : Math.min(3.5, Math.max(1, 1 + speedPxPerMs * 2.2));
              // 180 px = 24 detents => 7.5 px per detent
              const detents = (dy / 7.5) * velBoost * sens;
              accum += detents;
              angle += detents * 15; // 360 / 24 = 15 deg per detent
              dialAngles[w.id] = angle;
              applyDialArcDOM(w.id, angle);

              const whole = accum >= 0 ? Math.floor(accum) : Math.ceil(accum);
              if (whole !== 0) {
                accum -= whole;
                pendingDelta += whole;
                detentHaptic();
                if (!sliderTimers[w.id]) {
                  sliderTimers[w.id] = setTimeout(() => {
                    sliderTimers[w.id] = null;
                    flushDial(false);
                  }, SLIDER_THROTTLE_MS);
                }
              }
            });

            const finish = (cancelled) => {
              if (!active) return;
              active = false;
              tile.classList.remove("is-pressed", "is-fine");
              if (sliderTimers[w.id]) { clearTimeout(sliderTimers[w.id]); sliderTimers[w.id] = null; }
              const elapsed = performance.now() - startT;
              if (!cancelled && totalDist < 8 && elapsed < 350 && w.centerAction) {
                haptic(12);
                sendDeckAction(w, "center", false);
                pendingDelta = 0;
                return;
              }
              flushDial(true);
            };

            cap.addEventListener("pointerup", () => finish(false));
            cap.addEventListener("pointercancel", () => finish(true));
          }

          function bindEditTile(tile, cap, w) {
            tile.classList.toggle("is-selected", selectedWidgetId === w.id);
            tile.classList.toggle("is-swap-src", swapSourceId === w.id);

            cap.addEventListener("click", (e) => {
              e.preventDefault();
              e.stopPropagation();
              if (swapSourceId && swapSourceId !== w.id) {
                swapWidgets(swapSourceId, w.id);
                return;
              }
              if (selectedWidgetId === w.id && !swapSourceId) {
                openWidgetProperties(w.id);
                return;
              }
              selectedWidgetId = w.id;
              renderGrid();
              updateEditChrome();
            });

            const handle = document.createElement("button");
            handle.type = "button";
            handle.className = "deck-drag-handle";
            handle.textContent = "⋮⋮";
            handle.setAttribute("aria-label", `Drag to reorder ${w.title}`);
            let dragging = false, hoverTargetId = null;
            handle.addEventListener("pointerdown", (e) => {
              e.preventDefault();
              e.stopPropagation();
              dragging = true;
              hoverTargetId = null;
              selectedWidgetId = w.id;
              try { handle.setPointerCapture(e.pointerId); } catch {}
              tile.classList.add("is-swap-src");
            });
            handle.addEventListener("pointermove", (e) => {
              if (!dragging) return;
              const hit = document.elementFromPoint(e.clientX, e.clientY);
              const tEl = hit ? hit.closest(".deck-tile[data-widget-id]") : null;
              const tid = tEl ? tEl.dataset.widgetId : null;
              if (hoverTargetId && hoverTargetId !== tid) {
                const prev = widgetEls.get(hoverTargetId);
                if (prev) prev.classList.remove("is-drop-target");
              }
              if (tid && tid !== w.id) {
                hoverTargetId = tid;
                tEl.classList.add("is-drop-target");
              } else {
                hoverTargetId = null;
              }
            });
            const endDrag = () => {
              if (!dragging) return;
              dragging = false;
              tile.classList.remove("is-swap-src");
              if (hoverTargetId) {
                const prev = widgetEls.get(hoverTargetId);
                if (prev) prev.classList.remove("is-drop-target");
                const targetId = hoverTargetId;
                hoverTargetId = null;
                swapWidgets(w.id, targetId);
              }
            };
            handle.addEventListener("pointerup", endDrag);
            handle.addEventListener("pointercancel", endDrag);
            tile.appendChild(handle);
          }

          function buildWidgetEl(w) {
            const tile = document.createElement("div");
            const sw = Math.max(1, Math.min(4, (w.span && w.span.w) || 1));
            const sh = Math.max(1, Math.min(2, (w.span && w.span.h) || 1));
            tile.className = `deck-tile kind-${w.kind || "button"}`;
            tile.dataset.widgetId = w.id;
            tile.dataset.sw = String(sw);
            tile.dataset.sh = String(sh);
            tile.dataset.deckInteractive = "1";
            tile.dataset.origLegend = legendForAction(w);
            const accentHex = ACCENTS[String(w.accent || "").toLowerCase()] || ACCENTS.coral;
            tile.style.setProperty("--d-accent", accentHex);
            tile.setAttribute("role", "gridcell");

            const cap = document.createElement("button");
            cap.type = "button";
            cap.className = "deck-cap";
            cap.setAttribute("aria-label", w.title);

            if (w.kind === "slider") {
              const isVert = sh > sw;
              cap.classList.add("deck-slider-cap", isVert ? "vert" : "horiz");
              const hdr = document.createElement("div");
              hdr.className = "deck-slider-hdr";
              const left = document.createElement("div");
              left.style.cssText = "display:flex;align-items:center;gap:5px;min-width:0;";
              const ic = document.createElement("span");
              ic.className = "deck-icon-box";
              ic.appendChild(deckIcon(w.icon));
              const ttl = document.createElement("span");
              ttl.className = "deck-title";
              ttl.textContent = w.title;
              left.appendChild(ic); left.appendChild(ttl);
              const val = document.createElement("span");
              val.className = "deck-slider-val";
              val.textContent = "—%";
              hdr.appendChild(left); hdr.appendChild(val);

              const track = document.createElement("div");
              track.className = "deck-slider-track";
              const fill = document.createElement("div");
              fill.className = "deck-slider-fill";
              const ticks = document.createElement("div");
              ticks.className = "deck-slider-ticks";
              track.appendChild(fill); track.appendChild(ticks);
              cap.appendChild(hdr); cap.appendChild(track);
              tile.appendChild(cap);
              widgetEls.set(w.id, tile);
              const target = sliderTargetForAction(w.action);
              const initVal = sliderValues[w.id] !== undefined ? sliderValues[w.id] : readSliderFromTelemetry(target);
              if (initVal !== null && initVal !== undefined) sliderValues[w.id] = initVal;
              applySliderDOM(w.id, initVal, isVert);
              if (editMode) bindEditTile(tile, cap, w);
              else bindSlider(tile, cap, w);
              return tile;
            }

            if (w.kind === "dial") {
              cap.classList.add("deck-dial-cap");
              const meta = document.createElement("div");
              meta.className = "deck-dial-meta";
              const ttl = document.createElement("div");
              ttl.className = "deck-title";
              ttl.textContent = w.title;
              const leg = document.createElement("div");
              leg.className = "deck-legend";
              leg.textContent = tile.dataset.origLegend || "Drag ↕";
              const fine = document.createElement("span");
              fine.className = "deck-dial-fine";
              fine.textContent = "0.25× FINE";
              meta.appendChild(ttl); meta.appendChild(leg); meta.appendChild(fine);

              const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
              svg.setAttribute("viewBox", "0 0 48 48");
              svg.setAttribute("class", "deck-dial-svg");
              svg.setAttribute("aria-hidden", "true");
              const bgC = document.createElementNS("http://www.w3.org/2000/svg", "circle");
              bgC.setAttribute("cx", "24"); bgC.setAttribute("cy", "24"); bgC.setAttribute("r", "18");
              bgC.setAttribute("fill", "#100f0e"); bgC.setAttribute("stroke", "rgba(247,245,239,0.14)"); bgC.setAttribute("stroke-width", "3.5");
              const arc = document.createElementNS("http://www.w3.org/2000/svg", "circle");
              arc.setAttribute("cx", "24"); arc.setAttribute("cy", "24"); arc.setAttribute("r", "18");
              arc.setAttribute("fill", "none"); arc.setAttribute("stroke", accentHex); arc.setAttribute("stroke-width", "3.5");
              arc.setAttribute("stroke-linecap", "round"); arc.setAttribute("transform", "rotate(-90 24 24)");
              arc.setAttribute("class", "deck-dial-arc");
              const knob = document.createElementNS("http://www.w3.org/2000/svg", "circle");
              knob.setAttribute("r", "3.2"); knob.setAttribute("fill", "#f7f5ef");
              knob.setAttribute("class", "deck-dial-knob");
              svg.appendChild(bgC); svg.appendChild(arc); svg.appendChild(knob);

              cap.appendChild(meta); cap.appendChild(svg);
              tile.appendChild(cap);
              widgetEls.set(w.id, tile);
              applyDialArcDOM(w.id, dialAngles[w.id] || 0);
              if (editMode) bindEditTile(tile, cap, w);
              else bindDial(tile, cap, w);
              return tile;
            }

            // button | toggle
            const top = document.createElement("div");
            top.className = "deck-key-top";
            const ic = document.createElement("span");
            ic.className = "deck-icon-box";
            ic.appendChild(deckIcon(w.icon));
            const statusSlot = document.createElement("span");
            statusSlot.className = "deck-status-slot";
            const spinner = document.createElement("span");
            spinner.className = "deck-spinner";
            statusSlot.appendChild(spinner);
            if (w.kind === "toggle") {
              const dot = document.createElement("span");
              dot.className = "deck-latch-dot";
              statusSlot.appendChild(dot);
            }
            top.appendChild(ic); top.appendChild(statusSlot);

            const bottom = document.createElement("div");
            bottom.className = "deck-key-bottom";
            const ttl = document.createElement("div");
            ttl.className = "deck-title";
            ttl.textContent = w.title;
            const leg = document.createElement("div");
            leg.className = "deck-legend";
            leg.textContent = tile.dataset.origLegend;
            bottom.appendChild(ttl); bottom.appendChild(leg);

            cap.appendChild(top); cap.appendChild(bottom);
            tile.appendChild(cap);
            widgetEls.set(w.id, tile);

            if (w.kind === "toggle") {
              const tel = readToggleFromTelemetry(w);
              if (tel !== null) toggleState[w.id] = tel;
              applyToggleDOM(w.id);
            }
            if (editMode) bindEditTile(tile, cap, w);
            else bindButtonOrToggle(tile, cap, w);
            return tile;
          }

          function renderPagesBar() {
            const bar = $("deck-pages");
            if (!bar) return;
            const pages = getPages();
            const cur = getActivePage();
            const frag = document.createDocumentFragment();
            for (const p of pages) {
              const b = document.createElement("button");
              b.type = "button";
              b.className = "deck-page-pill" + (cur && cur.id === p.id ? " active" : "");
              b.setAttribute("role", "tab");
              b.setAttribute("aria-selected", cur && cur.id === p.id ? "true" : "false");
              b.dataset.pageId = p.id;
              b.appendChild(deckIcon(p.icon));
              const sp = document.createElement("span");
              sp.textContent = p.title;
              b.appendChild(sp);
              b.onclick = () => selectPage(p.id, true);
              frag.appendChild(b);
            }
            bar.replaceChildren(frag);
          }

          function renderGrid() {
            const grid = $("deck-grid");
            if (!grid) return;
            widgetEls.clear();
            const page = getActivePage();
            const frag = document.createDocumentFragment();
            if (!page || !Array.isArray(page.widgets) || !page.widgets.length) {
              const empty = document.createElement("div");
              empty.className = "deck-empty";
              empty.textContent = config ? "No widgets on this page." : "Loading deck configuration…";
              frag.appendChild(empty);
            } else {
              const sorted = page.widgets.slice().sort((a, b) => (a.order || 0) - (b.order || 0));
              for (const w of sorted) frag.appendChild(buildWidgetEl(w));
            }
            grid.replaceChildren(frag);
          }

          function renderAll() {
            renderPagesBar();
            renderGrid();
          }

          function selectPage(pageId, playHaptic = false) {
            const pages = getPages();
            if (!pages.some((p) => p.id === pageId)) return;
            activePageId = pageId;
            try { localStorage.setItem(PAGE_KEY, pageId); } catch {}
            if (playHaptic) haptic(8);
            renderAll();
          }

          function cyclePage(dir) {
            const pages = getPages();
            if (pages.length < 2) return;
            const curIdx = Math.max(0, pages.findIndex((p) => p.id === activePageId));
            const nextIdx = (curIdx + dir + pages.length) % pages.length;
            selectPage(pages[nextIdx].id, true);
          }

          function requestState() {
            if (!ws || ws.readyState !== WebSocket.OPEN) {
              setSyncBadge("offline", "Offline");
              return;
            }
            setSyncBadge("syncing", "Syncing");
            const payload = { type: "deck_get" };
            if (revision > 0) payload.ifRevision = revision;
            if (etag) payload.ifEtag = etag;
            send(payload);
          }

          // Wake Lock management (Docked Mode)
          async function acquireWakeLock() {
            if (!docked || tier !== "deck") return;
            if (!navigator.wakeLock || !navigator.wakeLock.request) return;
            if (wakeLockSentinel) return;
            try {
              wakeLockSentinel = await navigator.wakeLock.request("screen");
              wakeLockSentinel.addEventListener("release", () => { wakeLockSentinel = null; });
            } catch {}
          }
          function releaseWakeLock() {
            if (wakeLockSentinel) {
              try { wakeLockSentinel.release(); } catch {}
              wakeLockSentinel = null;
            }
          }
          document.addEventListener("visibilitychange", () => {
            if (document.visibilityState === "visible" && docked && tier === "deck") acquireWakeLock();
          });

          // OLED Dimming + Pixel Shift
          function applyDimUI() {
            const btn = $("deck-dim-btn");
            if (btn) {
              btn.textContent = dimMode === "dim" ? "Dim" : (dimMode === "black" ? "Blk" : "Norm");
              btn.classList.toggle("on", dimMode !== "normal");
            }
            document.body.classList.toggle("deck-black", tier === "deck" && dimMode === "black");
            if (dimMode !== "dim") {
              document.body.classList.remove("deck-dim-idle");
              clearTimeout(idleDimTimer); idleDimTimer = null;
            } else if (tier === "deck") {
              scheduleIdleDim();
            }
            if (pixelShiftTimer) { clearInterval(pixelShiftTimer); pixelShiftTimer = null; }
            if (tier === "deck" && dimMode === "black" && !REDUCED_MOTION()) {
              pixelShiftTimer = setInterval(() => {
                pixelShiftIdx = (pixelShiftIdx + 1) % SHIFT_OFFSETS.length;
                const [sx, sy] = SHIFT_OFFSETS[pixelShiftIdx];
                document.documentElement.style.setProperty("--deck-shift-x", `${sx}px`);
                document.documentElement.style.setProperty("--deck-shift-y", `${sy}px`);
              }, PIXEL_SHIFT_MS);
            } else {
              document.documentElement.style.setProperty("--deck-shift-x", "0px");
              document.documentElement.style.setProperty("--deck-shift-y", "0px");
            }
          }

          function scheduleIdleDim() {
            clearTimeout(idleDimTimer);
            if (tier !== "deck" || dimMode !== "dim") return;
            idleDimTimer = setTimeout(() => {
              if (tier === "deck" && dimMode === "dim") document.body.classList.add("deck-dim-idle");
            }, IDLE_DIM_MS);
          }

          function recordUserActivity() {
            if (document.body.classList.contains("deck-dim-idle")) {
              document.body.classList.add("deck-dim-restore");
              document.body.classList.remove("deck-dim-idle");
              setTimeout(() => document.body.classList.remove("deck-dim-restore"), 100);
            }
            if (dimMode === "dim" && tier === "deck") scheduleIdleDim();
          }

          function setDocked(next, pushOrPersist = true) {
            if (next && editMode) setEditMode(false);
            docked = !!next && tier === "deck";
            document.body.classList.toggle("deck-docked", docked);
            const fsBtn = $("deck-fullscreen-btn");
            if (fsBtn) fsBtn.classList.toggle("on", docked);
            if (pushOrPersist) saveDockedPref(docked);
            if (docked) {
              history.pushState({ glideDrawer: "deckDocked" }, "");
              acquireWakeLock();
            } else {
              releaseWakeLock();
            }
            syncTopChrome();
          }

          function syncToggles() {
            const page = getActivePage();
            if (!page || !Array.isArray(page.widgets)) return;
            const now = Date.now();
            for (const w of page.widgets) {
              if (w.kind === "toggle") {
                if (now < (toggleSuppressUntil[w.id] || 0)) continue;
                const tel = readToggleFromTelemetry(w);
                if (tel !== null) {
                  toggleState[w.id] = tel;
                  applyToggleDOM(w.id);
                }
              } else if (w.kind === "slider") {
                if (now < (sliderSuppressUntil[w.id] || 0)) continue;
                const target = sliderTargetForAction(w.action);
                const tel = readSliderFromTelemetry(target);
                if (tel !== null) {
                  sliderValues[w.id] = tel;
                  applySliderDOM(w.id, tel, w.span && w.span.h > w.span.w);
                }
              }
            }
          }

          // Zero-hijack edge/backdrop swipe for page switching
          let swipeStart = null;
          const scrollEl = $("deck-grid-scroll");
          if (scrollEl) {
            scrollEl.addEventListener("pointerdown", (e) => {
              recordUserActivity();
              const isEdge = e.clientX <= 24 || e.clientX >= window.innerWidth - 24;
              const isBackdrop = !e.target.closest("[data-deck-interactive]");
              if (isEdge || isBackdrop) {
                swipeStart = { x: e.clientX, y: e.clientY };
              } else {
                swipeStart = null;
              }
            }, { passive: true });
            scrollEl.addEventListener("pointerup", (e) => {
              if (!swipeStart) return;
              const dx = e.clientX - swipeStart.x;
              const dy = e.clientY - swipeStart.y;
              swipeStart = null;
              if (Math.abs(dx) > 28 && Math.abs(dx) > 1.8 * Math.abs(dy)) {
                cyclePage(dx < 0 ? 1 : -1);
              }
            }, { passive: true });
            scrollEl.addEventListener("pointercancel", () => { swipeStart = null; }, { passive: true });
          }

          // Wire Deck bar buttons
          $("deck-dim-btn").onclick = () => {
            const order = ["normal", "dim", "black"];
            dimMode = order[(order.indexOf(dimMode) + 1) % order.length];
            try { localStorage.setItem(DIM_KEY, dimMode); } catch {}
            applyDimUI();
            showToast(`OLED: ${dimMode}`, "deck", 1200);
          };
          $("deck-fullscreen-btn").onclick = () => setDocked(!docked, true);
          $("deck-exit-pill").onclick = () => setDocked(false, true);
          $("deck-chrome-btn").onclick = () => {
            chromeShown = !chromeShown;
            document.body.classList.toggle("deck-show-chrome", chromeShown);
            $("deck-chrome-btn").classList.toggle("on", chromeShown);
          };
          $("deck-edit-btn").onclick = () => {
            setEditMode(!editMode);
            document.dispatchEvent(new CustomEvent("deck-edit-toggle", { detail: { pageId: activePageId, editMode } }));
          };
          $("deck-add-btn").onclick = () => openAddWidgetSheet("hotkey");
          $("deck-undo-btn").onclick = () => undoLast(true);
          $("deck-reset-btn").onclick = () => openResetSheet();
          $("deck-done-btn").onclick = () => setEditMode(false);
          $("deck-sync").onclick = () => {
            if (pendingConflict) openConflictSheet(pendingConflict);
          };
          $("deck-sheet-backdrop").addEventListener("click", (e) => {
            if (e.target === $("deck-sheet-backdrop")) closeSheet();
          });

          // Load cached config immediately so Deck paints on first open before WS resolves
          loadCache();
          renderAll();
          applyDimUI();
          updateEditChrome();

          return {
            onEnter() {
              renderAll();
              if (loadDockedPref()) setDocked(true, false);
              applyDimUI();
              updateEditChrome();
              requestState();
            },
            onLeave() {
              if (editMode) setEditMode(false);
              if (docked) setDocked(false, false);
              chromeShown = false;
              document.body.classList.remove("deck-show-chrome", "deck-black", "deck-dim-idle", "deck-editing");
              clearTimeout(idleDimTimer); idleDimTimer = null;
              if (pixelShiftTimer) { clearInterval(pixelShiftTimer); pixelShiftTimer = null; }
              releaseWakeLock();
            },
            onOrientationChange() {
              if (tier === "deck") {
                const wantDocked = loadDockedPref();
                if (wantDocked !== docked) setDocked(wantDocked, false);
              }
            },
            onConnect() {
              send({ type: "modifiers_reset" });
              if (tier === "deck" || config) requestState();
            },
            onDisconnect() {
              setSyncBadge("offline", "Offline");
              for (const k of Object.keys(sliderSuppressUntil)) delete sliderSuppressUntil[k];
              for (const k of Object.keys(sliderTimers)) {
                if (sliderTimers[k]) clearTimeout(sliderTimers[k]);
                delete sliderTimers[k];
              }
              for (const [reqId, info] of pendingActions.entries()) {
                clearTimeout(info.runTimer);
                if (info.rollbackTimer) clearTimeout(info.rollbackTimer);
                const el = widgetEls.get(info.widgetId);
                if (el) {
                  el.classList.remove("is-running", "is-pending");
                  if (info.prevToggle !== undefined) {
                    toggleState[info.widgetId] = info.prevToggle;
                    applyToggleDOM(info.widgetId);
                  }
                  flashError(info.widgetId);
                }
                pendingActions.delete(reqId);
              }
              if (tier === "deck") showToast("Connection lost", "deck", 2400);
            },
            onDeckState(msg) {
              if (!msg || !msg.config) return;
              if (activeSheetKind === "conflict") return;
              config = msg.config;
              revision = Number(msg.revision || config.revision || 0);
              etag = String(msg.etag || "");
              if (typeof msg.micMuted === "boolean") micMuted = msg.micMuted;
              saveCache();
              setSyncBadge("synced", "Synced");
              if (tier === "deck") {
                renderAll();
                updateEditChrome();
              }
            },
            onSaveResult(msg) {
              if (!msg) return;
              if (msg.reqId && saveInFlightReqId === msg.reqId) saveInFlightReqId = null;
              if (msg.ok) {
                if (typeof msg.revision === "number") {
                  revision = msg.revision;
                  if (config) config.revision = msg.revision;
                }
                if (msg.etag) etag = String(msg.etag);
                saveCache();
                setSyncBadge("synced", "Synced");
                return;
              }
              if (msg.conflict || msg.status === 409) {
                openConflictSheet({
                  serverRevision: msg.serverRevision,
                  serverEtag: msg.serverEtag,
                  serverState: msg.serverState,
                });
                return;
              }
              setSyncBadge("offline", msg.status === 413 ? "Too big" : "Error");
              showToast(msg.error || "Deck save failed", String(msg.status || "err"), 3600);
            },
            onNotModified(msg) {
              if (msg && typeof msg.revision === "number") revision = msg.revision;
              if (msg && msg.etag) etag = String(msg.etag);
              setSyncBadge("synced", "Synced");
            },
            onActionResult(msg) {
              if (!msg) return;
              const info = pendingActions.get(msg.reqId);
              if (info) {
                pendingActions.delete(msg.reqId);
                clearTimeout(info.runTimer);
                if (info.rollbackTimer) clearTimeout(info.rollbackTimer);
              }
              const wid = msg.widgetId || (info && info.widgetId);
              const el = wid ? widgetEls.get(wid) : null;
              if (el) el.classList.remove("is-running", "is-pending");

              if (msg.state && typeof msg.state.micMuted === "boolean") {
                micMuted = msg.state.micMuted;
                saveCache();
                syncToggles();
              }

              if (msg.requiresConfirmation && wid) {
                showActionConfirm(
                  "deck_action",
                  { widgetId: wid, slot: (info && info.slot) || "tap", approvalId: msg.approvalId || null },
                  (info && info.title) || wid,
                  msg.reason
                );
                return;
              }

              if (msg.ok) {
                if (el) {
                  el.classList.add("is-ok");
                  setTimeout(() => el.classList.remove("is-ok"), 220);
                }
              } else {
                if (info && info.prevToggle !== undefined) {
                  toggleState[wid] = info.prevToggle;
                  applyToggleDOM(wid);
                }
                haptic([30, 40, 30]);
                const stepBadge = (typeof msg.failedStepIndex === "number" && typeof msg.totalSteps === "number")
                  ? `${msg.failedStepIndex + 1}/${msg.totalSteps}`
                  : "";
                if (wid) flashError(wid, stepBadge);
                if (msg.message || msg.error) {
                  showToast(msg.message || msg.error, stepBadge || "failed", 2800);
                }
              }
            },
            onCCState() { syncToggles(); },
            syncToggles,
            confirmAction(payload) {
              if (!payload || !payload.widgetId) return;
              const reqId = `da-${Date.now()}-${++reqSeq}`;
              pendingActions.set(reqId, { widgetId: payload.widgetId, slot: payload.slot || "tap", confirmed: true, runTimer: null, rollbackTimer: null, prevToggle: undefined, title: payload.widgetId });
              const out = { type: "deck_action", reqId, widgetId: payload.widgetId, slot: payload.slot || "tap", phase: "tap", confirmed: true };
              if (payload.approvalId) out.approvalId = payload.approvalId;
              send(out);
            },
            isDocked() { return docked; },
            setDocked,
            isEditing() { return editMode; },
            setEditMode,
            closeSheet,
            refreshShortcutsDatalist,
            handleCaptureKeydown(e) {
              if (typeof captureBTKeyHandler === "function") return captureBTKeyHandler(e);
              return false;
            },
            getState() {
              const p = getActivePage();
              return {
                revision,
                activePageId: p ? p.id : null,
                docked,
                editMode,
                selectedWidgetId,
                undoCount: undoStack.length,
                pageCount: getPages().length,
                widgetCount: totalWidgetCount(),
                syncStatus,
                dimMode,
              };
            },
          };
        })();

        window.addEventListener("resize", () => Deck.onOrientationChange());

        function connectWS() {
          const proto = location.protocol === "https:" ? "wss:" : "ws:";
          ws = new WebSocket(`${proto}//${location.host}/ws`);
          ws.binaryType = "arraybuffer";
          $("conn-dot").className = "dot";
          ws.onopen = () => {
            reconnectDelay = 1000;
            consecutiveCloseFailures = 0;
            lastCloseCode = 0;
            sysStatsSubscribed = false;
            ccSubscribed = false;
            lastMsgAt = Date.now();
            $("conn-dot").className = "dot ok";
            send({ type: "dock_get" });
            Deck.onConnect();
            if (pttActive && pttSentStart && dictateSessionId) {
              send({
                type: "audio_resume",
                sessionId: dictateSessionId,
                lastAckedSeq: dictateLastAckedSeq,
              });
              if (dictateUnackedRing.length > 0) {
                dictateSyncState = "syncing";
                for (let i = 0; i < dictateUnackedRing.length; i++) {
                  ws.send(dictateUnackedRing[i].pkt);
                }
              } else {
                dictateSyncState = "synced";
              }
              updateDictateSyncUI();
            }
          };
          ws.onmessage = (ev) => {
            lastMsgAt = Date.now();
            if (ev.data instanceof ArrayBuffer) {
              lastBinaryAt = lastMsgAt;
              framesDecoded++;
              handleBinary(ev.data).catch(() => {});
              return;
            }
            let msg;
            try { msg = JSON.parse(ev.data); } catch { return; }
            if (msg.type === "hello") {
              login = msg.login || "";
              vncURL = (typeof msg.vncURL === "string" && /^vnc:\/\//i.test(msg.vncURL)) ? msg.vncURL : null;
              if (vncURL) $("lock-vnc-btn").href = vncURL; else $("lock-vnc-btn").setAttribute("href", "#");
              if (!hasConnectedOnce) {
                hasConnectedOnce = true;
                preferredTier = normalizeTier(msg.tier);
                voiceMode = "dictate";
                updatePower(msg.power);
                setTier(preferredTier, false);
              } else {
                const savedKeepAwake = keepAwake;
                const targetTier = normalizeTier(preferredTier || tier || msg.tier);
                voiceMode = "dictate";
                updatePower(msg.power);
                keepAwake = savedKeepAwake;
                $("awake-btn").classList.toggle("awake", keepAwake);
                setTier(targetTier, true);
                if (tier === "video") {
                  send({ type: "keyframe" });
                }
                send({ type: "keep_awake", enabled: savedKeepAwake });
              }
              $("meta-title").textContent = appName;
              fitCanvas();
            } else if (msg.type === "power") {
              updatePower(msg.power);
            } else if (msg.type === "virtual_display") {
              const st = msg.status || {};
              virtualDisplayActive = !!st.active;
              virtualDisplayPreset = st.active ? (st.preset || null) : null;
              syncVDispBtn();
              if (st.error) {
                showToast(`Virtual display: ${st.error}`, "error", 3600);
              } else if (virtualDisplayActive) {
                const name = VDISP_NAMES[virtualDisplayPreset] || virtualDisplayPreset || "On";
                const dims = (st.width && st.height) ? `${st.width}×${st.height}` : "active";
                showToast(`Virtual display: ${name}`, dims, 2400);
              } else if (st.available === false) {
                showToast("Virtual display unavailable", "error", 3200);
              } else {
                showToast("Virtual display: Off", "", 1800);
              }
            } else if (msg.type === "pong") {
              if (typeof msg.ts === "number") {
                const rtt = Math.max(0, Date.now() - msg.ts);
                abrRttMs = rtt;
                if (tier === "video") {
                  send({ type: "video_stats", rttMs: rtt });
                }
              }
            } else if (msg.type === "stats") {
              abrBitrateKbps = msg.bitrateKbps || 0;
              if (typeof msg.rttMs === "number") abrRttMs = msg.rttMs;
            } else if (msg.type === "sys_stats") {
              sysStatsCount++;
              lastSysStatsAt = Date.now();
              lastSysStats = msg;
              const cpu = msg.cpu || {};
              const net = msg.net || {};
              pushHist(cpuTotalHist, Number(cpu.total || 0));
              pushHist(cpuSysHist, Number(cpu.sys || 0));
              pushHist(netRxHist, Number(net.rxBps || 0));
              pushHist(netTxHist, Number(net.txBps || 0));
              if (tier === "stats") renderSysStats(msg);
            } else if (msg.type === "cc_state") {
              lastCCState = msg;
              if (tier === "control") renderCCState(msg);
              Deck.onCCState(msg);
            } else if (msg.type === "deck_state") {
              Deck.onDeckState(msg);
            } else if (msg.type === "deck_save_result") {
              Deck.onSaveResult(msg);
            } else if (msg.type === "deck_not_modified") {
              Deck.onNotModified(msg);
            } else if (msg.type === "deck_action_result") {
              Deck.onActionResult(msg);
            } else if (msg.type === "cc_action_result") {
              const req = ccPendingRequests.get(msg.reqId);
              if (req) {
                ccPendingRequests.delete(msg.reqId);
                if (req.tileId && $(req.tileId)) $(req.tileId).classList.remove("pending");
              }
              if (msg.requiresConfirmation && req) {
                showActionConfirm("cc_action", { module: req.module, action: req.action, value: req.value, approvalId: msg.approvalId || null }, `${req.module}.${req.action}`, msg.reason);
              } else if (msg.message) {
                showToast(msg.message, msg.ok ? (msg.source || "ok") : "failed", msg.ok ? 2000 : 3500);
              } else if (msg.reason && !msg.ok) {
                showToast(msg.reason, "blocked", 3200);
              }
            } else if (msg.type === "dock_state") {
              renderDock(msg);
            } else if (msg.type === "dock_windows") {
              if (activeDockSheetApp && (!msg.bundleId || msg.bundleId === activeDockSheetApp.bundleId)) {
                openDockAppSheet(activeDockSheetApp, Array.isArray(msg.windows) ? msg.windows : []);
              }
            } else if (msg.type === "dock_action_result") {
              const req = dockPendingRequests.get(msg.reqId);
              if (req) dockPendingRequests.delete(msg.reqId);
              if (msg.requiresConfirmation && req) {
                showActionConfirm("dock_action", { ...req, approvalId: msg.approvalId || null }, `${req.action} ${req.name || req.bundleId || ""}`.trim(), msg.reason);
              } else if (msg.message && !msg.ok) {
                showToast(msg.message, "failed", 3000);
              } else if (msg.message && (req && (req.action === "pin" || req.action === "reveal" || req.action === "quit"))) {
                showToast(msg.message, "dock", 2000);
              }
            } else if (msg.type === "shortcuts_list") {
              shortcutNames = Array.isArray(msg.shortcuts) ? msg.shortcuts : [];
              if (appPickerOpen && appPickerFilter === "shortcuts") renderAppLauncher();
              if (typeof Deck !== "undefined") Deck.refreshShortcutsDatalist();
            } else if (msg.type === "audio_out_ack") {
              audioOutEnabled = !!msg.enabled;
              const btn = $("cc-audio-out-btn");
              if (btn) {
                btn.textContent = audioOutEnabled ? "On (0x11)" : "Off";
                btn.classList.toggle("accent", audioOutEnabled);
              }
              if (msg.error) showToast(msg.error, "audio", 3200);
            } else if (msg.type === "workflow_state") {
              wfRecording = !!msg.recording;
              const rb = $("cc-wf-record-btn");
              if (rb) {
                rb.classList.toggle("on", wfRecording);
                rb.textContent = wfRecording ? "■ Stop & Save" : "● Record Flow";
              }
              if ($("cc-wf-badge")) $("cc-wf-badge").textContent = wfRecording ? `REC (${(msg.steps || []).length})` : "T0 / BG";
              if (msg.savedName) showToast(`Saved workflow: ${msg.savedName}`, "workflow", 2500);
            } else if (msg.type === "workflow_list") {
              const wfs = Array.isArray(msg.workflows) ? msg.workflows : [];
              openCCSheet("Saved Workflows", "Runs in Background mode (0 B/s video).", wfs.map((w) => {
                const n = (w.steps || []).length;
                return {
                  label: w.name || w.trigger,
                  badge: `${n} ${n === 1 ? "step" : "steps"}`,
                  onClick: () => { send({ type: "workflow_record", action: "run", id: w.id, trigger: w.trigger }); hideCCSheet(); },
                };
              }));
            } else if (msg.type === "task_status") {
              if (msg.message) showToast(msg.message, msg.state || "task", msg.state === "running" ? 0 : 3000);
            } else if (msg.type === "menu_tree") {
              const items = Array.isArray(msg.items) ? msg.items : [];
              openCCSheet(`Menu Bar: ${msg.appName || "App"}`, "Tap to invoke via AXPress", items.map((p) => ({
                label: p,
                badge: "AX",
                onClick: () => { send({ type: "menu_invoke", pid: msg.pid, path: p }); hideCCSheet(); },
              })));
            } else if (msg.type === "blackout_ack") {
              audioOutEnabled = false;
              showToast(msg.message || "Blackout complete.", "locked", 4000);
            } else if (msg.type === "focus_state") {
              if (msg.appName) {
                appName = msg.appName;
                $("meta-title").textContent = msg.windowTitle ? `${appName} — ${msg.windowTitle}` : appName;
              }
              const sec = !!msg.isSecure;
              const ed = !!msg.isEditable;
              $("secure-warn").classList.toggle("hidden", !sec);
              $("ptt-btn").classList.toggle("armed", ed && !sec);
              if (ed && !sec) {
                if (!kbdOpen) setKbdOpen(true);
                if (!pttActive && navigator.mediaDevices && navigator.mediaDevices.getUserMedia) {
                  ensureMicReady().then(() => { if (!pttActive) scheduleIdleMicRelease(WARM_IDLE_MIC_RELEASE_MS); }).catch(() => {});
                }
              }
            } else if (msg.type === "clipboard") {
              const txt = msg.text || "";
              if (navigator.clipboard && navigator.clipboard.writeText && txt) {
                navigator.clipboard.writeText(txt).catch(() => {});
              }
              showToast(txt ? txt.slice(0, 60) : "(clipboard empty)", msg.redacted ? "scrubbed" : "copied", 3500);
            } else if (msg.type === "audio_ack") {
              applyDictateAck(msg.sessionId, msg.lastAckedSeq);
            } else if (msg.type === "transcript_partial") {
              if (msg.text) {
                voiceStats.partialsSeen++;
                if (voiceStats.firstPartialMs === null && voiceStats.pttDownAt > 0) {
                  voiceStats.firstPartialMs = Date.now() - voiceStats.pttDownAt;
                }
                voiceStats.lastPartialText = msg.text;
                dictatePartialText = msg.text;
                renderDictateStrip();
              }
            } else if (msg.type === "transcript_commit") {
              const now = Date.now();
              dictateLastCommitAt = now;
              if (msg.lastAckedSeq !== undefined) applyDictateAck(dictateSessionId, msg.lastAckedSeq);
              const txt = (msg.text || "").trim();
              const segId = (typeof msg.segId === "number") ? msg.segId : null;
              if (txt && (segId === null || !dictateCommittedIdSet.has(segId))) {
                if (segId !== null) dictateCommittedIdSet.add(segId);
                dictateCommittedSegments.push({ segId, text: txt });
              }
              dictatePartialText = "";
              voiceStats.lastTranscript = txt || voiceStats.lastTranscript;
              voiceStats.lastSttMs = Number(msg.sttMs || 0);
              if (voiceStats.audioEndAt > 0) {
                voiceStats.endToTranscriptMs = now - voiceStats.audioEndAt;
              }
              renderDictateStrip();
              if (txt) {
                const words = txt.split(/\s+/).filter(Boolean).length;
                if (msg.typedOk !== false) {
                  showToast(`Typed ${words} ${words === 1 ? "word" : "words"}`, `${Math.round(msg.sttMs || 0)}ms`, 2000);
                } else {
                  showToast(`Dictated ${words} ${words === 1 ? "word" : "words"} (not typed)`, "check field", 2600);
                }
              }
            } else if (msg.type === "transcript") {
              const now = Date.now();
              voiceStats.lastTranscript = msg.text || "";
              voiceStats.lastSttMs = Number(msg.sttMs || 0);
              if (voiceStats.audioEndAt > 0) {
                voiceStats.endToTranscriptMs = now - voiceStats.audioEndAt;
              }
              if (now - dictateLastCommitAt > 1200 && msg.text) {
                const words = msg.text.trim().split(/\s+/).filter(Boolean).length;
                showToast(`Typed ${words} ${words === 1 ? "word" : "words"}`, `STT ${Math.round(msg.sttMs || 0)}ms`, 2000);
              }
            } else if (msg.type === "result") {
              voiceStats.lastResultSummary = msg.summary || msg.request || "";
              voiceStats.lastResultTier = msg.tier || "";
              voiceStats.lastResultTotalMs = Number(msg.totalMs || 0);
              voiceStats.lastResultAt = Date.now();
              if (msg.pendingCommand) showApproval(msg.pendingCommand, msg.pendingReason, msg.approvalId || null);
              if (msg.tier !== "Dictate" || msg.ok === false) {
                showToast(msg.summary || msg.request, `${msg.tier || ""} · ${Math.round(msg.totalMs || 0)}ms · ${msg.tokens || 0} tok`, 3500);
              }
            } else if (msg.type === "status") {
              if (msg.message && !(pttActive && msg.active && /^Listening/.test(msg.message))) {
                showToast(msg.message, msg.active ? "…" : "", msg.active ? 0 : 2200);
              }
            } else if (msg.type === "error") {
              showToast(msg.message || "Error", "error", 4000);
            }
          };
          ws.onclose = async (ev) => {
            lastCloseCode = (ev && typeof ev.code === "number") ? ev.code : 0;
            $("conn-dot").className = "dot err";
            Deck.onDisconnect();
            if (pttActive) {
              dictateSyncState = "reconnecting";
              updateDictateSyncUI();
            }
            // Fast-timeout /api/me check so dead USB adb reverse fails over quickly instead of stalling.
            let unreachable = false;
            try {
              const ac = (typeof AbortController !== "undefined") ? new AbortController() : null;
              const tid = ac ? setTimeout(() => ac.abort(), 1500) : null;
              const me = await (await fetch("/api/me", ac ? { signal: ac.signal } : undefined)).json();
              if (tid) clearTimeout(tid);
              if (me && me.authenticated === false) {
                consecutiveCloseFailures = 0;
                try { localStorage.removeItem("glide_deck_cache_v1"); } catch {}
                $("app").classList.add("hidden");
                $("pair-view").classList.remove("hidden");
                $("pair-err").textContent = "Session expired — enter pairing token.";
                reconnectDelay = 1000;
                return;
              }
            } catch {
              unreachable = true;
            }
            consecutiveCloseFailures++;
            const isLocalUSB = location.hostname === "127.0.0.1" || location.hostname === "localhost";
            const shouldReprobe = unreachable && (isLocalUSB || consecutiveCloseFailures >= 2) &&
              window.GlideAndroid && window.GlideAndroid.reprobeEndpoint &&
              (Date.now() - lastReprobeAt > (isLocalUSB ? 1800 : 3000));
            if (shouldReprobe) {
              lastReprobeAt = Date.now();
              $("meta-title").textContent = "Switching endpoint…";
              window.GlideAndroid.reprobeEndpoint();
            } else {
              $("meta-title").textContent = unreachable
                ? `Reconnecting (${consecutiveCloseFailures})…`
                : "Reconnecting…";
            }
            setTimeout(connectWS, reconnectDelay);
            reconnectDelay = Math.min(8000, reconnectDelay * 1.6);
          };
        }

        async function enterApp() {
          $("pair-view").classList.add("hidden");
          $("app").classList.remove("hidden");
          connectWS();
        }

        async function doPair(token) {
          $("pair-err").textContent = "";
          const res = await fetch("/api/pair", {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({ token }),
          });
          const data = await res.json().catch(() => ({}));
          if (res.ok && data.ok) {
            if (location.search.includes("token=")) history.replaceState({}, "", "/");
            await enterApp();
          } else {
            $("pair-err").textContent = data.error || "Invalid token.";
          }
        }
        $("pair-submit").onclick = () => doPair($("pair-token").value.trim());
        $("pair-token").addEventListener("keydown", (e) => { if (e.key === "Enter") doPair($("pair-token").value.trim()); });

        // Boot: scrub #token= / ?token= immediately, then check existing session or auto-pair
        (async () => {
          const searchParams = new URLSearchParams(location.search);
          const hashParams = new URLSearchParams(location.hash.replace(/^#/, ""));
          const urlToken = hashParams.get("token") || searchParams.get("token");
          if (location.search.includes("token=") || location.hash.includes("token=")) {
            searchParams.delete("token");
            hashParams.delete("token");
            const qs = searchParams.toString();
            const hs = hashParams.toString();
            history.replaceState({}, "", location.pathname + (qs ? "?" + qs : "") + (hs ? "#" + hs : ""));
          }
          if (urlToken) {
            $("pair-token").value = urlToken;
            await doPair(urlToken);
            return;
          }
          try {
            const me = await (await fetch("/api/me")).json();
            if (me.authenticated) { await enterApp(); return; }
          } catch {}
          $("pair-token").focus();
        })();
      })();
      </script>
    </body>
    </html>
    """##
}
