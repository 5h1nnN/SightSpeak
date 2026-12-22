import asyncio
import unittest
from unittest.mock import patch

from starlette.requests import Request

from app.errors import ErrorCode, ServiceError
from app.main import run_model_request


class DisconnectTests(unittest.IsolatedAsyncioTestCase):
    async def test_disconnect_cancels_active_work(self):
        started = asyncio.Event()
        cancelled = asyncio.Event()

        async def receive():
            await started.wait()
            return {"type": "http.disconnect"}

        async def operation():
            started.set()
            try:
                await asyncio.Future()
            finally:
                cancelled.set()

        request = Request({"type": "http", "path": "/v1/scenes", "headers": []}, receive)
        response = await asyncio.wait_for(run_model_request(request, operation, 5), 1)
        self.assertEqual(response.status_code, 499)
        self.assertTrue(cancelled.is_set())

    async def test_disconnect_while_waiting_for_a_model_slot(self):
        unavailable = asyncio.Semaphore(0)
        entered = False

        async def receive():
            return {"type": "http.disconnect"}

        async def operation():
            nonlocal entered
            entered = True
            return "unused"

        request = Request({"type": "http", "path": "/v1/scenes", "headers": []}, receive)
        with patch("app.main.model_slots", unavailable):
            response = await asyncio.wait_for(run_model_request(request, operation, 5), 1)
            self.assertEqual(response.status_code, 499)
            self.assertFalse(entered)
            unavailable.release()
            self.assertTrue(await asyncio.wait_for(unavailable.acquire(), 1))

    async def test_normal_completion_cancels_disconnect_listener(self):
        listener_stopped = asyncio.Event()

        async def receive():
            try:
                await asyncio.Future()
            finally:
                listener_stopped.set()

        async def operation():
            await asyncio.sleep(0)
            return "valid output"

        request = Request({"type": "http", "path": "/v1/assessments", "headers": []}, receive)
        self.assertEqual(await run_model_request(request, operation, 1), "valid output")
        self.assertTrue(listener_stopped.is_set())

    async def test_timeout_preserves_contract(self):
        async def receive():
            await asyncio.Future()

        async def operation():
            await asyncio.Future()

        request = Request({"type": "http", "path": "/v1/assessments", "headers": []}, receive)
        with self.assertRaises(ServiceError) as error:
            await run_model_request(request, operation, 0.01)
        self.assertEqual(error.exception.code, ErrorCode.MODEL_TIMEOUT)
