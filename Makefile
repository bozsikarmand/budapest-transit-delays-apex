# Thin wrapper around ./run.sh (which also works without make).
.PHONY: up install demo test status sql down clean
up install demo test status sql down clean:
	./run.sh $@
