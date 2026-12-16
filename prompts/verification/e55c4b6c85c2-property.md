# Property-based tests

State a rule that must hold across inputs. Derive the expected result independently of the implementation.
Generate representative valid inputs, boundary cases and relevant invalid inputs. Check that filtering does not discard the difficult cases.
Record the seed, generator settings, case count and discarded cases. Shrink failures and replay the smallest counterexample.
When authorized to edit tests, retain a regression case. Passing sampled inputs does not prove the rule.
