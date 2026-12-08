# Verification

Follow tasks.md. Initialize each existing native-test fixture with terraform init -backend=false before terraform test; tests use mocked providers. Run Python helper tests with python3 -m unittest discover. Production capture and isolated recovery are not validation side effects.
