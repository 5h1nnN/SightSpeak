from enum import StrEnum


class ErrorCode(StrEnum):
    INVALID_IMAGE = "INVALID_IMAGE"
    INVALID_INPUT = "INVALID_INPUT"
    REQUEST_TOO_LARGE = "REQUEST_TOO_LARGE"
    VOCABULARY_UNAVAILABLE = "VOCABULARY_UNAVAILABLE"
    VOCABULARY_VERSION_MISMATCH = "VOCABULARY_VERSION_MISMATCH"
    MODEL_UNAVAILABLE = "MODEL_UNAVAILABLE"
    MODEL_TIMEOUT = "MODEL_TIMEOUT"
    INVALID_MODEL_OUTPUT = "INVALID_MODEL_OUTPUT"


ERRORS = {
    ErrorCode.INVALID_IMAGE: (422, False, "请选择包含清晰场景的 JPEG 或 PNG 图片。"),
    ErrorCode.INVALID_INPUT: (422, False, "请检查练习等级、任务与确认后的英文回答。"),
    ErrorCode.REQUEST_TOO_LARGE: (413, False, "请求内容过大，请重新选择或压缩图片。"),
    ErrorCode.VOCABULARY_UNAVAILABLE: (503, True, "词库暂时不可用，请稍后重试。"),
    ErrorCode.VOCABULARY_VERSION_MISMATCH: (409, False, "词库版本已更新，请重新生成练习任务。"),
    ErrorCode.MODEL_UNAVAILABLE: (503, True, "模型服务暂时不可用，请重试。"),
    ErrorCode.MODEL_TIMEOUT: (504, True, "AI 分析超时，请重试。"),
    ErrorCode.INVALID_MODEL_OUTPUT: (502, True, "AI 返回的结果未通过校验，请重试。"),
}


class ServiceError(Exception):
    def __init__(self, code: ErrorCode, message: str | None = None):
        self.code = code
        self.status, self.retryable, default = ERRORS[code]
        self.message = message or default
        super().__init__(self.message)

    def payload(self) -> dict:
        return {"code": self.code.value, "message": self.message, "retryable": self.retryable}
