import hashlib
import os
import tempfile

import boto3
import pandas as pd
from cryptography.fernet import Fernet


def hash_email(email: str) -> str:
    value = (email or "").strip().lower()
    return hashlib.sha256(value.encode("utf-8")).hexdigest()


def encrypt_email(email: str, fernet: Fernet) -> str:
    value = (email or "").strip().lower()
    return fernet.encrypt(value.encode("utf-8")).decode("utf-8")


def iter_processed_chunks(input_path: str, key: bytes, chunksize: int = 100_000):
    fernet = Fernet(key)

    for chunk in pd.read_csv(input_path, chunksize=chunksize):
        chunk["email_hash"] = chunk["email"].apply(hash_email)
        chunk["email_encrypted"] = chunk["email"].apply(
            lambda x: encrypt_email(x, fernet)
        )
        yield chunk.drop(columns=["email"])


def process_file(bucket: str, key: str, encryption_key: bytes) -> str:
    s3 = boto3.client("s3")
    filename = os.path.basename(key)
    output_key = f"processed/{filename}"

    with tempfile.TemporaryDirectory() as tmp_dir:
        input_path = os.path.join(tmp_dir, "input.csv")
        output_path = os.path.join(tmp_dir, "output.csv")

        s3.download_file(bucket, key, input_path)

        first_chunk = True
        for chunk in iter_processed_chunks(input_path, encryption_key):
            chunk.to_csv(
                output_path,
                mode="w" if first_chunk else "a",
                index=False,
                header=first_chunk,
            )
            first_chunk = False

        s3.upload_file(output_path, bucket, output_key)

    return output_key
