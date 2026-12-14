"""The download engine of the iPhone app: yt-dlp, driven by Swift through one JSON call per action.

There is no ffmpeg on iPhone, so only formats the iPhone plays by itself are chosen. When a site keeps picture and
sound apart, both files are downloaded and the app joins them with AVFoundation.
"""
import json

import _atlas  # built into the app: js(code) -> text, progress(job, json) -> keep going?

import yt_dlp
from yt_dlp.extractor.youtube.jsc._builtin.ejs import EJSBaseJCP
from yt_dlp.extractor.youtube.jsc.provider import JsChallengeProviderError, register_preference, register_provider
from yt_dlp.extractor.youtube.pot._provider import BuiltinIEContentProvider


@register_provider
class AppleJCP(EJSBaseJCP, BuiltinIEContentProvider):
    """Solves YouTube's JavaScript challenges with the iPhone's own JavaScriptCore."""
    PROVIDER_NAME = 'apple'
    JS_RUNTIME_NAME = 'apple'

    def is_available(self, /):
        return self._available

    def _run_js_runtime(self, stdin, /):
        try:
            return _atlas.js(stdin)
        except RuntimeError as e:
            raise JsChallengeProviderError(f'JavaScriptCore: {e}') from e


@register_preference(AppleJCP)
def _prefer_apple(provider, requests):
    return 2000


class Quiet:
    def __init__(self):
        self.lines = []

    def debug(self, message):
        self.lines.append(message)

    def info(self, message):
        self.lines.append(message)

    def warning(self, message):
        self.lines.append('WARNING: ' + message)

    def error(self, message):
        self.lines.append(message)


PLAYABLE_VIDEO = ('avc1', 'avc3', 'h264', 'hvc1', 'hev1', 'h265')
PLAYABLE_AUDIO = ('mp4a', 'aac', 'mp3', 'ac-3', 'ec-3', 'alac')


def _is(codec, names):
    return (codec or '').lower().startswith(names)


def _usable(f):
    # Pieces packed as MPEG-TS cannot be opened by AVFoundation, so streams come last (see _rank).
    return f.get('url') and not f.get('has_drm') and f.get('ext') in ('mp4', 'm4v', 'mov', 'm4a', 'mp3')


def _rank(f):
    direct = not (f.get('protocol') or '').startswith('m3u8')
    return (direct, f.get('height') or 0, f.get('fps') or 0, _is(f.get('vcodec'), ('avc1', 'h264')), f.get('tbr') or 0)


def choose(formats, audio_only, limit):
    """Returns the one file, or the picture and sound files, to download."""
    formats = [f for f in formats if _usable(f)]
    sound = [f for f in formats if f.get('vcodec') == 'none' and _is(f.get('acodec'), PLAYABLE_AUDIO)]
    # The original language first, then the best quality.
    sound.sort(key=lambda f: (f.get('language_preference') or -1, not (f.get('protocol') or '').startswith('m3u8'), f.get('abr') or f.get('tbr') or 0))
    # Small sites often do not say which codec a ready-made file has; the app checks the file afterwards.
    whole = [f for f in formats if f.get('vcodec') != 'none' and f.get('acodec') != 'none'
             and (not f.get('vcodec') or _is(f['vcodec'], PLAYABLE_VIDEO))]
    picture = [f for f in formats if _is(f.get('vcodec'), PLAYABLE_VIDEO) and f.get('acodec') == 'none']

    if audio_only and sound:
        return [sound[-1]]

    def best(items):
        fits = [f for f in items if min(f.get('height') or 0, f.get('width') or 9999) <= limit]
        return max(fits, key=_rank) if fits else min(items, key=lambda f: f.get('height') or 0) if items else None

    one, separate = best(whole), best(picture)
    if separate and (not one or _rank(separate)[:2] > _rank(one)[:2]):
        return [separate, sound[-1]] if sound else [separate]
    return [one] if one else []


def _options(log, **more):
    return {
        'logger': log, 'noprogress': True, 'quiet': True, 'verbose': True, 'cachedir': False, 'fixup': 'never',
        'noplaylist': True, 'playlist_items': '1', 'retries': 5, 'fragment_retries': 5, 'socket_timeout': 25,
        'js_runtimes': {}, **more,
    }


def _first(info):
    while info and info.get('entries') is not None:
        info = next((e for e in info['entries'] if e), None)
    return info


def _picture(info):
    if info.get('thumbnail'):
        return info['thumbnail']
    pictures = info.get('thumbnails') or []
    return pictures[-1].get('url') if pictures else None


def version(_):
    return {'engine': yt_dlp.version.__version__}


def check(_):
    """Test builds only: solves a challenge with YouTube's current player script."""
    import re
    import time
    from yt_dlp.extractor.youtube.jsc._director import initialize_jsc_director
    from yt_dlp.extractor.youtube.jsc.provider import JsChallengeRequest, JsChallengeType, NChallengeInput
    log = Quiet()
    with yt_dlp.YoutubeDL(_options(log)) as ydl:
        page = ydl.urlopen('https://www.youtube.com/iframe_api').read().decode()
        player = re.search(r'player\\?/([0-9a-fA-F]{8})\\?/', page)[1]
        url = f'https://www.youtube.com/s/player/{player}/player_ias.vflset/en_US/base.js'
        director = initialize_jsc_director(ydl.get_info_extractor('Youtube'))
        began = time.time()
        request = JsChallengeRequest(JsChallengeType.N, NChallengeInput(url, ['ZdZIqFPQK-Ty8wId']))
        solved = [answer.output.results for _, answer in director.bulk_solve([request])]
    return {'player': player, 'solved': solved, 'seconds': round(time.time() - began, 1), 'log': log.lines[-4:]}


def search(args):
    log = Quiet()
    with yt_dlp.YoutubeDL(_options(log, extract_flat=True, playlist_items=None)) as ydl:
        found = ydl.extract_info(f'ytsearch15:{args["text"]}', download=False)
    return {'results': [{
        'url': f'https://www.youtube.com/watch?v={e["id"]}', 'title': e.get('title') or '', 'by': e.get('channel') or e.get('uploader') or '',
        'seconds': e.get('duration'), 'thumbnail': f'https://i.ytimg.com/vi/{e["id"]}/mqdefault.jpg',
    } for e in found.get('entries') or [] if e and len(e.get('id') or '') == 11]}


def download(args):
    job, log, chosen = args['job'], Quiet(), []

    def pick(ctx):
        chosen[:] = choose(ctx['formats'], args['audio'], args['limit'])
        if not chosen:
            raise yt_dlp.utils.ExtractorError('NO_IPHONE_FORMAT', expected=True)
        yield from chosen

    def tell(data):
        if not _atlas.progress(job, json.dumps(data)):
            raise yt_dlp.utils.DownloadCancelled

    sizes = {}

    def hook(d):
        info = d.get('info_dict') or {}
        total = d.get('total_bytes') or d.get('total_bytes_estimate') or 0
        sizes[info.get('format_id')] = (d.get('downloaded_bytes') or 0, total)
        planned = [f.get('filesize') or f.get('filesize_approx') or 0 for f in chosen]
        whole = max(sum(t for _, t in sizes.values()), sum(planned))
        part = min(0.99, sum(n for n, _ in sizes.values()) / whole) if whole else None
        tell({'part': part, 'speed': d.get('speed'), 'title': info.get('title')})

    with yt_dlp.YoutubeDL(_options(log, format=pick, progress_hooks=[hook], overwrites=True,
                                   outtmpl=args['folder'] + '/%(format_id)s.%(ext)s')) as ydl:
        try:
            tell({'part': None})
            info = _first(ydl.extract_info(args['url'], download=True))
        except Exception as e:
            e.log = log.lines
            raise
    if not info:
        raise yt_dlp.utils.DownloadError('Nothing to download was found at this link.')
    files = [{'path': f['filepath'], 'picture': f.get('vcodec') != 'none', 'height': f.get('height')} for f in info.get('requested_downloads') or []]
    return {'title': info.get('title') or 'Video', 'thumbnail': _picture(info), 'files': files,
            'solver': next((x for x in log.lines if 'Solving JS' in x), None)}


def call(name, text):
    """The only function Swift calls. It always returns JSON."""
    try:
        return json.dumps({'search': search, 'download': download, 'version': version, 'check': check}[name](json.loads(text)))
    except yt_dlp.utils.DownloadCancelled:
        return json.dumps({'cancelled': True})
    except Exception as e:
        message = yt_dlp.utils.remove_start(yt_dlp.utils.remove_terminal_sequences(str(e)), 'ERROR: ')
        return json.dumps({'error': message or type(e).__name__, 'log': getattr(e, 'log', [])[-25:]})
