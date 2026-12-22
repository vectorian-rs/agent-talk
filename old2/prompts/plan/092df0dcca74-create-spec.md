# Create a specification

Describe the user, problem, observable requirements and exclusions. Include success and refusal scenarios. Use supplied findings or available read tools at the pin. Flag missing evidence and decisions in questions. Leave files unchanged.

With spec_path, return only JSON matching:

{"behavior":"requirements","findings":"repository findings and paths","constraints":"limits","decisions":"known decisions","verification":"independent checks","questions":"","scenarios":[{"id":"R1","must":"behavior","when":"condition","then":"observable result"}]}

Use nonblank strings up to 4096 bytes except questions (empty when resolved). Give 1–24 scenarios with unique short alphanumeric IDs and single-line fields. No fences.
