from io import BytesIO

from PIL import Image, ImageOps, UnidentifiedImageError

from app.errors import ErrorCode, ServiceError

MAX_IMAGE_BYTES = 2 * 1024 * 1024
MAX_PIXELS = 16_000_000
MAX_LONG_EDGE = 1280


def prepare_image(data: bytes, content_type: str | None) -> bytes:
    """Validate and normalize the actual image, without forwarding metadata."""
    if not data or len(data) > MAX_IMAGE_BYTES:
        raise ServiceError(ErrorCode.INVALID_IMAGE, "请选择 2 MB 以内的场景图片。")
    try:
        with Image.open(BytesIO(data)) as image:
            expected = {"JPEG": "image/jpeg", "PNG": "image/png"}.get(image.format)
            if expected is None or content_type not in (None, "application/octet-stream", expected):
                raise ValueError("Image format is unsupported or does not match MIME type")
            if min(image.size) < 64 or image.width * image.height > MAX_PIXELS:
                raise ValueError("Image dimensions are outside the supported range")
            image.load()
            image = ImageOps.exif_transpose(image)
            image.thumbnail((MAX_LONG_EDGE, MAX_LONG_EDGE))
            if "A" in image.getbands():
                foreground = image.convert("RGBA")
                background = Image.new("RGBA", image.size, "white")
                background.alpha_composite(foreground)
                image = background.convert("RGB")
            else:
                image = image.convert("RGB")
            output = BytesIO()
            image.save(output, format="JPEG", quality=85, optimize=True)
            return output.getvalue()
    except (UnidentifiedImageError, Image.DecompressionBombError, OSError, ValueError) as exc:
        raise ServiceError(ErrorCode.INVALID_IMAGE) from exc
